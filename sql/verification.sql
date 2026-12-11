SELECT 'stg.products' AS table_name, count(*) FROM stg.products
UNION ALL SELECT 'stg.orders', count(*) FROM stg.orders
UNION ALL SELECT 'stg.order_items', count(*) FROM stg.order_items
UNION ALL SELECT 'ods.products', count(*) FROM ods.products
UNION ALL SELECT 'ods.orders', count(*) FROM ods.orders
UNION ALL SELECT 'ods.order_items', count(*) FROM ods.order_items
UNION ALL SELECT 'ods.product_history', count(*) FROM ods.product_history;
SELECT batch_id, batch_seq, status, error_message FROM etl.batches ORDER BY batch_seq, batch_id;
SELECT * FROM etl.pipeline_state;
SELECT * FROM ods.product_history WHERE product_id = 1 ORDER BY valid_from;
SELECT order_id, line_no, count(*) FROM ods.order_items GROUP BY order_id, line_no HAVING count(*) > 1;
