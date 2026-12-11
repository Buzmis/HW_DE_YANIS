-- проверяем показатели без фильтров
SELECT
    SUM(revenue) AS revenue,
    COUNT(DISTINCT order_id) AS orders_count,
    SUM(quantity) AS items_sold,
    ROUND(SUM(revenue) / SUM(quantity), 2) AS avg_item_price
FROM dm.sales_detail;

-- проверяем показатели с фильтрами дашборда
SELECT
    SUM(revenue) AS revenue,
    COUNT(DISTINCT order_id) AS orders_count,
    SUM(quantity) AS items_sold,
    ROUND(SUM(revenue) / SUM(quantity), 2) AS avg_item_price
FROM dm.sales_detail
WHERE category = 'спорт'
    AND sale_date BETWEEN '2026-11-02' AND '2026-11-04';

-- проверяем динамику выручки за выбранный период
SELECT
    sale_date,
    SUM(revenue) AS revenue
FROM dm.sales_detail
WHERE category = 'спорт'
    AND sale_date BETWEEN '2026-11-02' AND '2026-11-04'
GROUP BY sale_date
ORDER BY sale_date;
