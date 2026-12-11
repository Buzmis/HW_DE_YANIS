SELECT
    sale_date,
    SUM(revenue) AS revenue
FROM dm.daily_sales
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
GROUP BY sale_date
ORDER BY sale_date
