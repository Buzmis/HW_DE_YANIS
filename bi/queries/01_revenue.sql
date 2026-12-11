SELECT
    COALESCE(SUM(revenue), 0) AS revenue
FROM dm.daily_sales
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
