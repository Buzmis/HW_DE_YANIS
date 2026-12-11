CREATE SCHEMA IF NOT EXISTS etl;
CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS ods;

CREATE TABLE IF NOT EXISTS etl.batches (
    batch_id text PRIMARY KEY,
    batch_seq integer NOT NULL CHECK (batch_seq > 0),
    checksum text NOT NULL,
    status text NOT NULL CHECK (status IN ('staged', 'validated', 'applying', 'checked', 'succeeded', 'rejected')),
    loaded_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    error_message text
);
CREATE UNIQUE INDEX IF NOT EXISTS batches_success_sequence ON etl.batches(batch_seq) WHERE status = 'succeeded';
CREATE TABLE IF NOT EXISTS etl.pipeline_state (
    singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
    last_batch_seq integer NOT NULL DEFAULT 0,
    active_batch_id text REFERENCES etl.batches(batch_id)
);
INSERT INTO etl.pipeline_state(singleton) VALUES (true) ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS stg.products (
    batch_id text REFERENCES etl.batches(batch_id), row_number integer,
    product_id text, product_name text, category text, price text, updated_at text,
    loaded_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(batch_id, row_number)
);
CREATE TABLE IF NOT EXISTS stg.orders (
    batch_id text REFERENCES etl.batches(batch_id), row_number integer,
    order_id text, ordered_at text, status text, updated_at text,
    loaded_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(batch_id, row_number)
);
CREATE TABLE IF NOT EXISTS stg.order_items (
    batch_id text REFERENCES etl.batches(batch_id), row_number integer,
    order_id text, line_no text, product_id text, quantity text, unit_price text, updated_at text,
    loaded_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(batch_id, row_number)
);

CREATE TABLE IF NOT EXISTS ods.products (
    product_id bigint PRIMARY KEY, product_name text NOT NULL, category text NOT NULL,
    price numeric(12,2) NOT NULL CHECK (price > 0), updated_at timestamptz NOT NULL,
    batch_id text NOT NULL REFERENCES etl.batches(batch_id)
);
CREATE TABLE IF NOT EXISTS ods.orders (
    order_id bigint PRIMARY KEY, ordered_at timestamptz NOT NULL,
    status text NOT NULL CHECK (status IN ('new', 'paid', 'shipped', 'cancelled')),
    updated_at timestamptz NOT NULL, batch_id text NOT NULL REFERENCES etl.batches(batch_id),
    CHECK (ordered_at <= updated_at)
);
CREATE TABLE IF NOT EXISTS ods.order_items (
    order_id bigint NOT NULL, line_no integer NOT NULL CHECK (line_no > 0),
    product_id bigint NOT NULL, quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(12,2) NOT NULL CHECK (unit_price > 0), updated_at timestamptz NOT NULL,
    batch_id text NOT NULL REFERENCES etl.batches(batch_id), PRIMARY KEY (order_id, line_no)
);
-- ссылки позиций проверяются до и после dbt, чтобы модели можно было запускать независимо
CREATE TABLE IF NOT EXISTS ods.product_history (
    product_id bigint NOT NULL, product_name text NOT NULL, category text NOT NULL,
    price numeric(12,2) NOT NULL CHECK (price > 0), valid_from timestamptz NOT NULL,
    valid_to timestamptz, is_current boolean NOT NULL,
    batch_id text NOT NULL REFERENCES etl.batches(batch_id),
    PRIMARY KEY (product_id, valid_from),
    CHECK ((is_current AND valid_to IS NULL) OR (NOT is_current AND valid_to > valid_from))
);
CREATE UNIQUE INDEX IF NOT EXISTS product_one_current ON ods.product_history(product_id) WHERE is_current;
