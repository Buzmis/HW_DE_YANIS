import argparse
import csv
import hashlib
import json
import logging
import os
import re
import subprocess
from contextlib import contextmanager
from datetime import datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path

import psycopg2
from psycopg2.extras import RealDictCursor, execute_values

from generate_data import FIELDS

ROOT = Path(__file__).resolve().parents[1]
KEYS = {"products": ["product_id"], "orders": ["order_id"], "order_items": ["order_id", "line_no"]}
log = logging.getLogger(__name__)


class QualityError(ValueError):
    pass


@contextmanager
def database():
    conn = psycopg2.connect(host=os.environ["SHOP_DB_HOST"], dbname=os.environ["SHOP_DB_NAME"],
                            user=os.environ["SHOP_DB_USER"], password=os.environ["SHOP_DB_PASSWORD"],
                            connect_timeout=10, options="-c timezone=UTC -c statement_timeout=60000")
    try:
        with conn:
            yield conn
    finally:
        conn.close()


def setup():
    with database() as conn, conn.cursor() as cur:
        cur.execute((ROOT / "sql/schema.sql").read_text())
    log.info("схемы и таблицы готовы")


def validate_batch(batch_id):
    if not re.fullmatch(r"batch_[a-z0-9_]+", batch_id):
        raise ValueError("недопустимый batch_id")
    root = Path(os.environ.get("SAMPLE_DATA_DIR", ROOT / "sample_data")).resolve()
    folder = (root / batch_id).resolve()
    if folder.parent != root:
        raise ValueError("пакет находится за пределами каталога данных")
    manifest_bytes = (folder / "manifest.json").read_bytes()
    manifest = json.loads(manifest_bytes)
    if manifest["batch_id"] != batch_id or type(manifest["batch_seq"]) is not int or manifest["batch_seq"] < 1:
        raise ValueError("неверный идентификатор или номер пакета")
    if set(manifest["files"]) != {f"{name}.csv" for name in FIELDS}:
        raise ValueError("неверный состав файлов пакета")
    digest = hashlib.sha256(manifest_bytes)
    rows = {}
    for table, fields in FIELDS.items():
        path = folder / f"{table}.csv"
        content = path.read_bytes()
        info = manifest["files"][path.name]
        if hashlib.sha256(content).hexdigest() != info["sha256"]:
            raise ValueError(f"не совпадает контрольная сумма {path.name}")
        with path.open(encoding="utf-8", newline="") as source:
            reader = csv.DictReader(source)
            if reader.fieldnames != fields:
                raise ValueError(f"неверные колонки {path.name}")
            rows[table] = list(reader)
        if len(rows[table]) != info["rows"] or any(None in row or None in row.values() for row in rows[table]):
            raise ValueError(f"неверное количество строк или полей {path.name}")
        digest.update(content)
    log.info("пакет %s проверен, строки %s", batch_id, {k: len(v) for k, v in rows.items()})
    return manifest, digest.hexdigest(), rows


def locked_state(cur):
    cur.execute("SELECT * FROM etl.pipeline_state WHERE singleton FOR UPDATE")
    return cur.fetchone()


def guard(cur, batch_id, allowed):
    state = locked_state(cur)
    if state["active_batch_id"] not in (None, batch_id):
        raise ValueError(f"сначала восстановите пакет {state['active_batch_id']}")
    cur.execute("SELECT * FROM etl.batches WHERE batch_id = %s", (batch_id,))
    batch = cur.fetchone()
    if not batch or batch["status"] not in allowed:
        raise ValueError(f"пакет {batch_id} не готов к этому шагу")
    if batch["status"] != "succeeded" and state["active_batch_id"] != batch_id:
        raise ValueError("пакет не владеет текущей обработкой")
    return batch


def load_stg(batch_id):
    manifest, checksum, rows = validate_batch(batch_id)
    setup()
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        state = locked_state(cur)
        if state["active_batch_id"] not in (None, batch_id):
            raise ValueError(f"сначала восстановите пакет {state['active_batch_id']}")
        cur.execute("SELECT * FROM etl.batches WHERE batch_id = %s", (batch_id,))
        existing = cur.fetchone()
        if existing:
            if existing["checksum"] != checksum:
                raise ValueError("содержимое зарегистрированного batch_id изменено")
            if existing["status"] == "rejected":
                raise QualityError("пакет отклонен, исправление передайте с новым batch_id и тем же batch_seq")
            log.info("пакет %s уже в STG, повтор не добавляет строки", batch_id)
            return
        if manifest["batch_seq"] != state["last_batch_seq"] + 1:
            raise ValueError("нарушен порядок пакетов")
        cur.execute("INSERT INTO etl.batches(batch_id, batch_seq, checksum, status) VALUES (%s, %s, %s, 'staged')",
                    (batch_id, manifest["batch_seq"], checksum))
        for table, fields in FIELDS.items():
            values = [(batch_id, number, *[row[name] for name in fields]) for number, row in enumerate(rows[table], 1)]
            if values:
                execute_values(cur, f"INSERT INTO stg.{table}(batch_id, row_number, {', '.join(fields)}) VALUES %s", values)
        cur.execute("UPDATE etl.pipeline_state SET active_batch_id = %s WHERE singleton", (batch_id,))
    log.info("пакет %s атомарно сохранен в STG", batch_id)


def typed_row(table, row):
    result = {}
    for name in FIELDS[table]:
        value = row[name]
        if value is None or not value.strip():
            raise QualityError(f"обязательное поле {name} пусто")
        value = value.strip()
        if name.endswith('_id') or name in ('line_no', 'quantity'):
            if not re.fullmatch(r"[0-9]+", value):
                raise QualityError(f"неверный целочисленный тип {name}")
            value = int(value)
            limit = 2147483647 if name in ('line_no', 'quantity') else 9223372036854775807
            if not 0 < value <= limit:
                raise QualityError(f"поле {name} должно быть положительным и помещаться в тип БД")
        elif name in ('price', 'unit_price'):
            if not re.fullmatch(r"[0-9]+(?:\.[0-9]{1,2})?", value):
                raise QualityError(f"поле {name} должно быть положительным числом с точностью до копеек")
            value = Decimal(value)
            if not Decimal('0') < value < Decimal('10000000000'):
                raise QualityError(f"поле {name} вне диапазона numeric(12,2)")
        elif name in ('ordered_at', 'updated_at'):
            try:
                value = datetime.fromisoformat(value)
            except ValueError as exc:
                raise QualityError(f"неверная дата {name}") from exc
            if value.tzinfo is None or value.utcoffset().total_seconds() != 0:
                raise QualityError(f"поле {name} должно содержать время UTC")
        result[name] = value
    if table == 'orders':
        if result['status'] not in ('new', 'paid', 'shipped', 'cancelled'):
            raise QualityError('неизвестный статус заказа')
        if result['ordered_at'] > result['updated_at']:
            raise QualityError('дата заказа позже времени изменения')
    return result


def key(table, row):
    return tuple(row[name] for name in KEYS[table])


def check_stg(batch_id):
    errors = []
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        batch = guard(cur, batch_id, ('staged', 'validated', 'applying', 'checked', 'succeeded'))
        if batch['status'] == 'succeeded':
            log.info('успешный пакет не применяется повторно')
            return
        incoming, existing = {}, {}
        for table in FIELDS:
            cur.execute(f"SELECT * FROM ods.{table}")
            existing[table] = {key(table, row): row for row in cur.fetchall()}
            cur.execute(f"SELECT * FROM stg.{table} WHERE batch_id = %s ORDER BY row_number", (batch_id,))
            incoming[table] = {}
            for raw in cur.fetchall():
                try:
                    row = typed_row(table, raw)
                    business_key = key(table, row)
                    if business_key in incoming[table]:
                        raise QualityError('дублируется бизнес-ключ внутри пакета')
                    incoming[table][business_key] = row
                    old = existing[table].get(business_key)
                    if old:
                        if row['updated_at'] < old['updated_at']:
                            raise QualityError('опоздавшее изменение существующей записи')
                        if row['updated_at'] == old['updated_at'] and any(row[f] != old[f] for f in FIELDS[table]):
                            raise QualityError('разные значения при одинаковом updated_at')
                except (QualityError, InvalidOperation) as exc:
                    errors.append(f"{table} строка {raw['row_number']} {exc}")
        for row in incoming['order_items'].values():
            if (row['order_id'],) not in existing['orders'] and (row['order_id'],) not in incoming['orders']:
                errors.append(f"позиция {key('order_items', row)} ссылается на отсутствующий заказ")
            if (row['product_id'],) not in existing['products'] and (row['product_id'],) not in incoming['products']:
                errors.append(f"позиция {key('order_items', row)} ссылается на отсутствующий товар")
        if errors:
            message = '; '.join(errors[:20])
            if batch['status'] in ('staged', 'validated'):
                cur.execute("UPDATE etl.batches SET status = 'rejected', error_message = %s WHERE batch_id = %s", (message, batch_id))
                cur.execute("UPDATE etl.pipeline_state SET active_batch_id = NULL WHERE singleton")
            else:
                cur.execute("UPDATE etl.batches SET error_message = %s WHERE batch_id = %s", (message, batch_id))
        elif batch['status'] == 'staged':
            cur.execute("UPDATE etl.batches SET status = 'validated' WHERE batch_id = %s", (batch_id,))
    if errors:  # фиксирую отклонение до исключения, иначе транзакция откатит статус
        raise QualityError('; '.join(errors[:20]))
    log.info('проверки STG прошли для %s', batch_id)


def dbt(command, batch_id):
    args = ['/opt/dbt-venv/bin/dbt', command, '--project-dir', str(ROOT / 'dbt'),
            '--profiles-dir', str(ROOT / 'dbt'), '--vars', json.dumps({'batch_id': batch_id})]
    subprocess.run(args, check=True, timeout=240)


def run_dbt(batch_id):
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        batch = guard(cur, batch_id, ('validated', 'applying', 'checked', 'succeeded'))
        if batch['status'] == 'succeeded':
            log.info('dbt run пропущен для уже успешного пакета')
            return
        cur.execute("UPDATE etl.batches SET status = 'applying', error_message = NULL WHERE batch_id = %s", (batch_id,))
    dbt('run', batch_id)


def update_product_history(batch_id):
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        batch = guard(cur, batch_id, ('applying', 'checked', 'succeeded'))
        if batch['status'] == 'succeeded':
            return
        cur.execute((ROOT / 'sql/product_history.sql').read_text(), {'batch_id': batch_id})
    log.info('история товаров обновлена для %s', batch_id)


def check_ods(batch_id):
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        guard(cur, batch_id, ('applying', 'checked', 'succeeded'))
    dbt('test', batch_id)
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        batch = guard(cur, batch_id, ('applying', 'checked', 'succeeded'))
        cur.execute((ROOT / 'sql/check_ods.sql').read_text())
        errors = [dict(row) for row in cur.fetchall() if row['violations']]
        if errors:
            raise QualityError(f'нарушения ODS {errors}')
        if batch['status'] != 'succeeded':
            for table, fields in FIELDS.items():
                cur.execute(f"SELECT * FROM ods.{table}")
                actual = {key(table, row): row for row in cur.fetchall()}
                cur.execute(f"SELECT * FROM stg.{table} WHERE batch_id = %s", (batch_id,))
                for raw in cur.fetchall():
                    expected = typed_row(table, raw)
                    found = actual.get(key(table, expected))
                    if found is None or any(found[f] != expected[f] for f in fields):
                        raise QualityError(f'результат {table} не совпадает с пакетом')
            cur.execute("UPDATE etl.batches SET status = 'checked' WHERE batch_id = %s", (batch_id,))
    log.info('проверки ODS, ссылок, истории и значений пакета прошли')


def mark_batch_success(batch_id):
    with database() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        batch = guard(cur, batch_id, ('checked', 'succeeded'))
        if batch['status'] == 'succeeded':
            return
        cur.execute("UPDATE etl.batches SET status = 'succeeded', completed_at = now(), error_message = NULL WHERE batch_id = %s", (batch_id,))
        cur.execute("UPDATE etl.pipeline_state SET last_batch_seq = %s, active_batch_id = NULL WHERE singleton", (batch['batch_seq'],))
    log.info('пакет %s успешно завершен', batch_id)


STEPS = [validate_batch, load_stg, check_stg, run_dbt, update_product_history, check_ods, mark_batch_success]

if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s')
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=['setup'] + [fn.__name__ for fn in STEPS])
    parser.add_argument('--batch-id')
    args = parser.parse_args()
    if args.step == 'setup':
        setup()
    else:
        if not args.batch_id:
            parser.error('--batch-id обязателен')
        next(fn for fn in STEPS if fn.__name__ == args.step)(args.batch_id)
