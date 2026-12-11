SELECT
    category,
    SUM(revenue) AS revenue
FROM dm.daily_sales
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
GROUP BY category
ORDER BY revenue DESC
