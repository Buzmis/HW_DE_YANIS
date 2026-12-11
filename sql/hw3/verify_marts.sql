-- проверяем созданные объекты
\dt dm.*
\dv dm.*

-- смотрим примеры строк детальной витрины
SELECT *
FROM dm.sales_detail
ORDER BY order_id, line_no
LIMIT 10;

-- смотрим примеры строк агрегированной витрины
SELECT *
FROM dm.daily_sales
ORDER BY sale_date, category
LIMIT 15;

-- считаем показатели детальной витрины
SELECT
    COUNT(*) AS lines_count,
    COUNT(DISTINCT order_id) AS orders_count,
    SUM(quantity) AS items_sold,
    SUM(revenue) AS revenue,
    ROUND(SUM(revenue) / SUM(quantity), 2) AS avg_item_price
FROM dm.sales_detail;

-- считаем показатели агрегированной витрины
SELECT
    COUNT(*) AS groups_count,
    SUM(items_sold) AS items_sold,
    SUM(revenue) AS revenue,
    ROUND(SUM(revenue) / SUM(items_sold), 2) AS avg_item_price
FROM dm.daily_sales;

-- смотрим выручку по категориям
SELECT
    category,
    SUM(revenue) AS revenue,
    SUM(items_sold) AS items_sold
FROM dm.daily_sales
GROUP BY category
ORDER BY revenue DESC;
