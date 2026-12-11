SELECT
    ROUND(
        SUM(revenue) / NULLIF(SUM(items_sold), 0),
        2
    ) AS avg_item_price
FROM dm.daily_sales
WHERE 1 = 1
[[AND {{sale_date}}]]
[[AND {{category}}]]
