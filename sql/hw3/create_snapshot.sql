BEGIN;

CREATE TABLE IF NOT EXISTS dm.sales_snapshot (
    order_id bigint NOT NULL,
    line_no integer NOT NULL,
    product_id bigint NOT NULL,
    sale_date date NOT NULL,
    category text NOT NULL,
    quantity integer NOT NULL,
    unit_price numeric(12,2) NOT NULL,
    revenue numeric NOT NULL,
    PRIMARY KEY (order_id, line_no)
);

COMMIT;
