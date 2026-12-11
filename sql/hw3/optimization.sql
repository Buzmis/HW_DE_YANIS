\timing on

-- проверяем количество строк в витринах
SELECT
    (SELECT COUNT(*) FROM dm.sales_detail) AS detail_rows,
    (SELECT COUNT(*) FROM dm.daily_sales) AS aggregate_rows;

-- рассчитываем показатели из детальной витрины
SELECT
    category,
    SUM(revenue) AS revenue,
    SUM(quantity) AS items_sold,
    ROUND(SUM(revenue) / SUM(quantity), 2) AS avg_item_price
FROM dm.sales_detail
GROUP BY category
ORDER BY category;

-- рассчитываем те же показатели из агрегированной витрины
SELECT
    category,
    SUM(revenue) AS revenue,
    SUM(items_sold) AS items_sold,
    ROUND(SUM(revenue) / SUM(items_sold), 2) AS avg_item_price
FROM dm.daily_sales
GROUP BY category
ORDER BY category;

-- смотрим план выполнения до оптимизации
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    category,
    SUM(revenue) AS revenue,
    SUM(quantity) AS items_sold,
    ROUND(SUM(revenue) / SUM(quantity), 2) AS avg_item_price
FROM dm.sales_detail
GROUP BY category
ORDER BY category;

-- смотрим план выполнения после оптимизации
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    category,
    SUM(revenue) AS revenue,
    SUM(items_sold) AS items_sold,
    ROUND(SUM(revenue) / SUM(items_sold), 2) AS avg_item_price
FROM dm.daily_sales
GROUP BY category
ORDER BY category;
