# ДЗ2. ETL-пайплайн интернет-магазина

Всем привет! Это мое второе ДЗ по Data Engineering. Первое ДЗ я не делал, поэтому решил собрать небольшой пайплайн с нуля на примере интернет-магазина.

Идея простая: загружаю данные из CSV в PostgreSQL, обрабатываю их через dbt, проверяю качество данных и сохраняю историю изменений товаров. Всем этим управляет Airflow. До аналитических витрин пока не добрался, они будут в следующем ДЗ.

## Как все устроено

```mermaid
flowchart LR
    A[CSV + manifest] --> B[STG: сырые данные]
    B --> C[Проверки STG]
    C --> D[dbt: типизация и MERGE]
    D --> E[ODS: актуальные данные]
    E --> F[SCD2: история товаров]
    F --> G[Проверки ODS]
    G --> H[ETL: фиксация прогресса]
```

Airflow 2.11.0 (LocalExecutor), PostgreSQL 16.16, Python 3.11, dbt Core 1.9.8, dbt-postgres 1.9.1. Все сервисы запускаются через Docker Compose. В одном PostgreSQL используются отдельные базы `airflow` (метаданные оркестратора) и `shop` (данные проекта). Один активный DAG run и один слот выполнения ограничивают нагрузку и исключают параллельную обработку пакетов в DAG.

## Источник данных

Данные для магазина я сгенерировал сам. Внешних API и персональных данных тут нет. CSV находятся в `sample_data/`, генератор `src/generate_data.py` детерминирован и использует фиксированные даты и формулы. Каждый пакет содержит `products.csv`, `orders.csv`, `order_items.csv` и `manifest.json` с номером пакета, количеством строк и SHA-256 каждого файла.

| Пакет | Товары | Заказы | Позиции | Назначение |
|---|---:|---:|---:|---|
| batch_001 | 100 | 300 | 900 | Первичная загрузка |
| batch_002 | 30 | 70 | 150 | 10 новых и 20 измененных товаров, 50 новых и 20 измененных заказов, 150 новых позиций |
| batch_bad | 1 | 1 | 1 | Отрицательная цена и нулевое количество |

## Что хранится в базе

STG хранит исходные поля как text, а также `batch_id`, `row_number`, `loaded_at`. Первичный ключ каждой таблицы STG: `(batch_id, row_number)`. Сырые записи сохраняются даже при отклонении пакета.

| Таблица ODS | Гранулярность и ключ | Основные поля |
|---|---|---|
| products | Один товар, product_id | product_name, category, price |
| orders | Один заказ, order_id | ordered_at, status |
| order_items | Одна позиция заказа, (order_id, line_no) | product_id, quantity, unit_price |
| product_history | Одна версия товара, (product_id, valid_from) | product_name, category, price, valid_to, is_current |

Актуальные таблицы содержат `updated_at` и `batch_id`; история содержит `batch_id` версии. Идентификаторы имеют тип bigint, количество и номер позиции integer, цены numeric(12,2), даты timestamptz. Связи позиций с заказами и товарами проверяются до и после преобразований.

Схема `etl` содержит `batches` (номер, контрольная сумма, статус, время и ошибка пакета) и `pipeline_state` (последний успешно обработанный номер и активный пакет).

## Что делает DAG

DAG называется `shop_pipeline`. Запускаю его вручную, передавая `batch_id`. Расписание здесь не нужно, поскольку хочу сам контролировать порядок загрузки пакетов.

| Задача | Назначение |
|---|---|
| validate_batch | Проверка manifest, состава CSV, колонок, количества строк и контрольных сумм |
| load_stg | Создание схем и атомарная загрузка исходных строк, регистрация пакета |
| check_stg | Проверки типов, обязательных полей, ключей, ссылок, времени и бизнес-правил |
| run_dbt | Запуск dbt run для текущего пакета |
| update_product_history | Обновление SCD2 в одной транзакции |
| check_ods | dbt test и SQL-проверки результата |
| mark_batch_success | Фиксация успешного пакета и прогресса |

## Как работает инкремент

Чтобы понимать, какой пакет нужно обрабатывать следующим, использую `batch_seq`: новый пакет должен иметь номер `last_batch_seq + 1`. Контрольная сумма фиксирует содержимое зарегистрированного batch_id. Изменение содержимого под тем же идентификатором запрещено.

Модели dbt выбирают только строки текущего пакета. Новые бизнес-ключи вставляются, существующие обновляются через MERGE только при более новом `updated_at`. Одинаковое время и одинаковые значения не требуют обновления; одинаковое время с разными значениями и более старые изменения существующих записей отклоняются. Новая запись с более ранней датой допустима, если проходит проверки. Физические удаления не поддерживаются; отмена заказа передается статусом cancelled.

Успешный пакет при повторе не добавляет строки STG, не запускает повторный MERGE и не создает версии истории. Проверки ODS выполняются снова. Прогресс меняется только после успешного завершения всех проверок.

При частичном техническом сбое активный пакет блокирует следующий. Нужно повторно запустить тот же batch_id с неизменными файлами. MERGE и обновление истории рассчитаны на повторное выполнение. Отдельные модели dbt не образуют единую транзакцию: до завершения восстановления ODS может содержать частично примененный пакет. Отклоненный на STG пакет сохраняется для диагностики; исправленный пакет передается с новым batch_id и тем же ожидаемым batch_seq.

## Что сделал с dbt и историей товаров

Источники STG описал в `dbt/models/sources.yml`. Три typed-модели используют source и материализацию ephemeral для типизации. Три ODS-модели используют ref и incremental с merge и бизнес-ключами. Airflow вызывает dbt run и dbt test из отдельного Python-окружения контейнера.

Для SCD2 написал отдельный SQL-скрипт `sql/product_history.sql`. Изменение названия, категории или цены закрывает текущую версию и создает новую. Время берется из `updated_at` источника (UTC), интервалы полуоткрытые `[valid_from, valid_to)`. У текущей версии `valid_to IS NULL`, `is_current = true`. Неизмененные атрибуты не создают новую версию. Частичный уникальный индекс ограничивает число текущих версий одной на товар; проверки контролируют интервалы и соответствие актуальным товарам. Физические удаления товаров не моделируются.

## Как проверяю качество данных

До ODS проверяются обязательные поля, типы, положительные цены и количество, уникальность бизнес-ключей, допустимые статусы, UTC, ссылки и конфликты версий. После преобразований выполняются 26 dbt-тестов (not_null, unique, relationships и собственные SQL-тесты), дополнительные SQL-проверки и сверка значений текущего пакета. Ошибка проверки приводит к failed в Airflow.

## Как запустить проект

Требуются Docker с Compose v2 или новее, Python 3 и Git. Все запускал на Intel Mac, выделив Docker 4 GiB памяти. Хотелось, чтобы ноутбук пережил не только это ДЗ, но и следующее.

```bash
git clone https://github.com/Buzmis/HW_DE_YANIS.git
cd HW_DE_YANIS
python3 src/create_env.py
docker compose config --quiet
docker compose build airflow-init
docker compose up -d
docker compose ps -a
```

`src/create_env.py` создает локальный `.env` со случайными секретами и не перезаписывает существующий. Переменные описаны в `.env.example`. Файл `.env` в Git не добавляем. После запуска нужно дождаться статуса healthy у postgres, scheduler и webserver. airflow-init должен завершиться с кодом 0.

Airflow UI: http://127.0.0.1:18080. Логин и пароль: AIRFLOW_ADMIN_USER и AIRFLOW_ADMIN_PASSWORD из локального `.env`. База shop доступна на 127.0.0.1:15432, роль shop, пароль SHOP_DB_PASSWORD. В контейнерах используется хост postgres. Данные и логи хранятся в именованных volumes.

```bash
docker compose exec -T airflow-scheduler airflow dags list-import-errors
docker compose exec -T airflow-scheduler airflow dags unpause shop_pipeline
```

CSV уже входят в репозиторий. При необходимости их можно воспроизвести командой `python3 src/generate_data.py`.

## Как я проверял пайплайн

Для проверки я сделал четыре запуска на чистой базе: первая загрузка, инкремент, повтор второго пакета и загрузка заведомо плохих данных. Если будете повторять, запускайте команды по очереди и дожидайтесь завершения каждой в Graph UI. После каждого запуска можно выполнить SQL-проверку ниже.

```bash
docker compose exec -T airflow-scheduler airflow dags trigger shop_pipeline --run-id demo_001 --conf '{"batch_id":"batch_001"}'
# после success
docker compose exec -T airflow-scheduler airflow dags trigger shop_pipeline --run-id demo_002 --conf '{"batch_id":"batch_002"}'
# после success
docker compose exec -T airflow-scheduler airflow dags trigger shop_pipeline --run-id demo_003 --conf '{"batch_id":"batch_002"}'
# после success
docker compose exec -T airflow-scheduler airflow dags trigger shop_pipeline --run-id demo_004 --conf '{"batch_id":"batch_bad"}'
# ожидается failed
```

```bash
docker compose exec -T postgres psql -U postgres -d shop < sql/verification.sql
docker compose exec -T airflow-scheduler airflow dags list-runs -d shop_pipeline
```

Проверка уникальности всех ключей ODS (ожидается равенство столбцов):

```sql
SELECT 'products' AS entity, count(*) AS rows, count(DISTINCT product_id) AS unique_keys FROM ods.products
UNION ALL SELECT 'orders', count(*), count(DISTINCT order_id) FROM ods.orders
UNION ALL SELECT 'order_items', count(*), count(DISTINCT (order_id, line_no)) FROM ods.order_items
UNION ALL SELECT 'product_history', count(*), count(DISTINCT (product_id, valid_from)) FROM ods.product_history;
```

Для повторной демонстрации на уже обработанной базе нужны новые run_id; для воспроизведения первичной загрузки нужна чистая база. Удалять существующие volumes ради проверки не нужно. `docker compose stop` останавливает сервисы, `docker compose up -d` возобновляет работу. `docker compose down` сохраняет volumes; `down -v` удаляет данные.

## Что получилось (11.12.2026)

| Таблица | demo_001 | demo_002 | demo_003 | demo_004 |
|---|---:|---:|---:|---:|
| stg.products | 100 | 130 | 130 | 131 |
| stg.orders | 300 | 370 | 370 | 371 |
| stg.order_items | 900 | 1050 | 1050 | 1051 |
| ods.products | 100 | 110 | 110 | 110 |
| ods.orders | 300 | 350 | 350 | 350 |
| ods.order_items | 900 | 1050 | 1050 | 1050 |
| ods.product_history | 100 | 130 | 130 | 130 |
| last_batch_seq | 1 | 2 | 2 | 2 |

Первые три запуска прошли успешно, четвертый упал, как и планировалось. Наверное, единственный момент в этом ДЗ, когда красный цвет в Airflow меня порадовал. В demo_002 dbt выполнил три MERGE, все 26 тестов прошли. SQL-вывод demo_002 и demo_003 идентичен. В demo_004 check_stg обнаружил ошибки цены и количества, следующие задачи не выполнялись, пакет rejected, проверенные показатели ODS не изменились.

Для наглядности посмотрел историю товара с `product_id = 1`: цена 101.37 и категория «спорт» действовали с 01.11 до 15.11.2026 UTC; с 15.11 действует цена 106.37 и категория «аксессуары». После повтора осталось две версии.

| Сценарий | Graph | SQL | Статусы задач |
|---|---|---|---|
| Первичная загрузка | [PNG](evidence/demo/01_initial_load.png) | [SQL output](evidence/demo/01_initial_load.txt) | [Tasks](evidence/demo/01_task_states.txt) |
| Инкремент | [PNG](evidence/demo/02_incremental_load.png) | [SQL output](evidence/demo/02_incremental_load.txt) | [Tasks](evidence/demo/02_task_states.txt) |
| Повтор | [PNG](evidence/demo/03_replay.png) | [SQL output](evidence/demo/03_replay.txt) | [Tasks](evidence/demo/03_task_states.txt) |
| Ошибка качества | [PNG](evidence/demo/04_quality_failure.png) | [SQL output](evidence/demo/04_quality_failure.txt) | [Tasks](evidence/demo/04_task_states.txt) |

Еще сохранил несколько логов, чтобы можно было посмотреть, что происходило внутри задач: [история запусков](evidence/demo/dag_runs.txt), [dbt run](evidence/demo/02_dbt_log.txt), [26 тестов](evidence/demo/02_quality_log.txt), [ошибка STG](evidence/demo/04_error_log.txt), [сравнение повторов](evidence/demo/03_comparison.txt).

Перед основными запусками также проверял компоненты отдельно на тестовой базе: [17 успешных сценариев](evidence/preliminary/components.txt), включая сравнение контрольных сумм ODS, повтор старого пакета, частичный сбой и восстановление. Это не логи демонстрационных DAG run.

## Где что лежит

- `dags/` - оркестрация Airflow.
- `src/` - генерация данных, настройка окружения, шаги пайплайна и предварительные проверки.
- `sql/` - инициализация баз, схемы, SCD2, проверки и диагностические запросы.
- `dbt/` - источники, модели, тесты и конфигурация.
- `sample_data/` - три фиксированных пакета CSV.
- `evidence/` - фактические результаты инфраструктурных, предварительных и демонстрационных проверок.
- `Dockerfile`, `docker-compose.yml`, `requirements.lock.txt` - воспроизводимое окружение.
