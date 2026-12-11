"""Технические проверки на отдельной пустой базе, не демонстрация для сдачи."""
import hashlib
import json
import logging
import os
import subprocess
import tempfile
from pathlib import Path

import psycopg2

import generate_data as data
import pipeline as p


TABLES = ['products', 'orders', 'order_items', 'product_history']
RESULTS = []


def record(name, details=None):
    RESULTS.append({'test': name, 'status': 'PASS', 'details': details})
    print('technical test passed', name, details or '', flush=True)


def snapshot():
    result = {}
    with p.database() as conn, conn.cursor() as cur:
        for table in TABLES:
            cur.execute(f'SELECT row_to_json(t)::text FROM ods.{table} t ORDER BY row_to_json(t)::text')
            rows = [row[0] for row in cur.fetchall()]
            result[table] = {'count': len(rows), 'sha256': hashlib.sha256('\n'.join(rows).encode()).hexdigest()}
    return result


def state():
    with p.database() as conn, conn.cursor() as cur:
        cur.execute('SELECT last_batch_seq, active_batch_id FROM etl.pipeline_state')
        return cur.fetchone()


def run(batch_id):
    for step in p.STEPS:
        step(batch_id)


def expect_error(fn, exception, message):
    try:
        fn()
    except exception as exc:
        assert message in str(exc), str(exc)
        print('expected technical error', str(exc)[:300], flush=True)
    else:
        raise AssertionError('ожидаемая ошибка не возникла')


def fixture(batch_id, rows, seq=3):
    data.write_batch(Path(os.environ['SAMPLE_DATA_DIR']), batch_id, seq, rows)


def main():
    if not os.environ['SHOP_DB_NAME'].startswith('shop_preliminary_'):
        raise ValueError('тесты разрешены только на отдельной базе shop_preliminary_*')
    p.setup()
    assert all(v['count'] == 0 for v in snapshot().values()), 'нужна пустая тестовая база'
    with tempfile.TemporaryDirectory(prefix='shop-preliminary-') as folder:
        os.environ['SAMPLE_DATA_DIR'] = folder
        data.generate(Path(folder))
        for original in (p.ROOT / 'sample_data').rglob('*'):
            if original.is_file():
                assert original.read_bytes() == (Path(folder) / original.relative_to(p.ROOT / 'sample_data')).read_bytes()
        record('deterministic_dataset')
        run('batch_001')
        first = snapshot()
        assert [first[t]['count'] for t in TABLES] == [100, 300, 900, 100]
        record('initial_load', first)
        run('batch_001')
        assert snapshot() == first
        record('initial_replay_exact_values')

        p.load_stg('batch_002')
        expect_error(lambda: p.mark_batch_success('batch_002'), ValueError, 'не готов')
        p.check_stg('batch_002')
        original_dbt = p.dbt

        def interrupted_dbt(command, batch_id):
            subprocess.run(['/opt/dbt-venv/bin/dbt', 'run', '--select', 'products', '--project-dir', str(p.ROOT / 'dbt'),
                            '--profiles-dir', str(p.ROOT / 'dbt'), '--vars', json.dumps({'batch_id': batch_id})], check=True)
            raise RuntimeError('тестовая остановка после первой модели dbt')

        p.dbt = interrupted_dbt
        try:
            expect_error(lambda: p.run_dbt('batch_002'), RuntimeError, 'тестовая остановка')
        finally:
            p.dbt = original_dbt
        partial = snapshot()
        assert [partial[t]['count'] for t in TABLES] == [110, 300, 900, 100]
        assert state() == (1, 'batch_002')
        expect_error(lambda: p.load_stg('batch_bad'), ValueError, 'сначала восстановите')
        record('partial_dbt_failure_blocks_next_batch', partial)
        p.run_dbt('batch_002')
        before_history = snapshot()
        try:
            with p.database() as conn, conn.cursor() as cur:
                cur.execute((p.ROOT / 'sql/product_history.sql').read_text(), {'batch_id': 'batch_002'})
                cur.execute('SELECT 1 / 0')
        except psycopg2.errors.DivisionByZero:
            pass
        else:
            raise AssertionError('SQL должен завершиться ошибкой')
        assert snapshot() == before_history
        record('scd_transaction_rollback')
        p.update_product_history('batch_002')
        after_history = snapshot()
        p.update_product_history('batch_002')
        assert snapshot() == after_history
        p.check_ods('batch_002')
        assert state() == (1, 'batch_002')
        record('checkpoint_waits_for_final_step')
        run('batch_002')  # повтор после изменений и проверок, но до фиксации успеха
        second = snapshot()
        assert [second[t]['count'] for t in TABLES] == [110, 350, 1050, 130]
        assert state() == (2, None)
        record('recovery_after_partial_failure', second)
        run('batch_002')
        run('batch_001')
        assert snapshot() == second
        record('successful_and_old_batch_replays')
        with p.database() as conn, conn.cursor() as cur:
            cur.execute('SELECT valid_from::text, valid_to::text, is_current, price::text FROM ods.product_history WHERE product_id=1 ORDER BY valid_from')
            history = cur.fetchall()
        assert len(history) == 2 and history[0][1] == history[1][0]
        assert history[0][2] is False and history[1][2] is True
        record('scd_product_1', history)

        _, _, rows = p.validate_batch('batch_002')
        rows['products'][0]['price'] = '999.00'
        fixture('batch_002', rows, 2)
        expect_error(lambda: p.load_stg('batch_002'), ValueError, 'содержимое зарегистрированного')
        assert snapshot() == second
        record('immutable_batch_id')
        p.load_stg('batch_bad')
        expect_error(lambda: p.check_stg('batch_bad'), p.QualityError, 'положительным')
        assert snapshot() == second and state() == (2, None)
        expect_error(lambda: p.load_stg('batch_bad'), p.QualityError, 'новым batch_id')
        record('bad_batch_preserves_all_ods_values')

        valid_product = data.product(1, True)
        cases = {
            'duplicate': {'products': [valid_product, valid_product], 'orders': [], 'order_items': []},
            'null': {'products': [dict(valid_product, product_name='')], 'orders': [], 'order_items': []},
            'late': {'products': [data.product(1)], 'orders': [], 'order_items': []},
            'conflict': {'products': [dict(valid_product, price='999.00')], 'orders': [], 'order_items': []},
            'reference': {'products': [], 'orders': [], 'order_items': [dict(data.items(351, 352)[0], order_id='99999')]},
        }
        for label, rows in cases.items():
            batch_id = 'batch_test_' + label
            fixture(batch_id, rows)
            p.load_stg(batch_id)
            expect_error(lambda: p.check_stg(batch_id), p.QualityError, '')
            assert snapshot() == second and state() == (2, None)
            record('reject_' + label)
        fixture('batch_out_of_order', {'products': [], 'orders': [], 'order_items': []}, 4)
        expect_error(lambda: p.load_stg('batch_out_of_order'), ValueError, 'порядок')
        record('sequence_boundary')

        corrected = {'products': [dict(data.product(1, True), price='200.00', updated_at=data.T3)],
                     'orders': [dict(data.order(351), updated_at=data.T3)],
                     'order_items': [dict(data.items(351, 352)[0], quantity='1', updated_at=data.T3)]}
        fixture('batch_corrected', corrected)
        run('batch_corrected')
        assert state() == (3, None)
        final = snapshot()
        assert [final[t]['count'] for t in TABLES] == [110, 351, 1051, 131]
        record('recovery_from_rejected_batch_new_id', final)
    print('PRELIMINARY_RESULTS_JSON', json.dumps(RESULTS, ensure_ascii=False), flush=True)


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s')
    main()
