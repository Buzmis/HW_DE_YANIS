SELECT
    COUNT(DISTINCT order_id) AS orders_count
FROM dm.sales_detail
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
