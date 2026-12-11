SELECT
    COALESCE(SUM(items_sold), 0) AS items_sold
FROM dm.daily_sales
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
