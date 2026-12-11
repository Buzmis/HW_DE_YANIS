BEGIN;

CREATE SCHEMA IF NOT EXISTS dm;

-- создаем детальную витрину продаж
CREATE OR REPLACE VIEW dm.sales_detail AS
SELECT
    o.order_id,
    i.line_no,
    i.product_id,
    (o.ordered_at AT TIME ZONE 'UTC')::date AS sale_date,
    h.category,
    i.quantity,
    i.unit_price,
    i.quantity * i.unit_price AS revenue
FROM ods.orders o
JOIN ods.order_items i
    ON o.order_id = i.order_id
JOIN ods.product_history h
    ON i.product_id = h.product_id
    AND o.ordered_at >= h.valid_from
    AND (
        o.ordered_at < h.valid_to
        OR h.valid_to IS NULL
    )
WHERE o.status = 'paid';

-- создаем агрегированную витрину
CREATE TABLE IF NOT EXISTS dm.daily_sales (
    sale_date date NOT NULL,
    category text NOT NULL,
    revenue numeric NOT NULL CHECK (revenue > 0),
    items_sold bigint NOT NULL CHECK (items_sold > 0),
    orders_count bigint NOT NULL CHECK (orders_count > 0),
    PRIMARY KEY (sale_date, category)
);

COMMIT;
