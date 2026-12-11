-- считаем основные показатели продаж
SELECT
    COUNT(DISTINCT o.order_id) AS orders_count,
    COUNT(*) AS lines_count,
    SUM(i.quantity) AS items_sold,
    SUM(i.quantity * i.unit_price) AS revenue
FROM ods.orders o
JOIN ods.order_items i ON o.order_id = i.order_id
WHERE o.status = 'paid';

-- проверяем покрытие историческими категориями
WITH history_check AS (
    SELECT
        i.order_id,
        i.line_no,
        COUNT(h.product_id) AS history_matches
    FROM ods.order_items i
    JOIN ods.orders o ON i.order_id = o.order_id
    LEFT JOIN ods.product_history h
        ON i.product_id = h.product_id
        AND o.ordered_at >= h.valid_from
        AND (
            o.ordered_at < h.valid_to
            OR h.valid_to IS NULL
        )
    WHERE o.status = 'paid'
    GROUP BY i.order_id, i.line_no
)
SELECT
    history_matches,
    COUNT(*) AS lines_count
FROM history_check
GROUP BY history_matches
ORDER BY history_matches;

-- смотрим распределение продаж по дням
SELECT
    (o.ordered_at AT TIME ZONE 'UTC')::date AS sale_date,
    COUNT(DISTINCT o.order_id) AS orders_count,
    SUM(i.quantity * i.unit_price) AS revenue
FROM ods.orders o
JOIN ods.order_items i ON o.order_id = i.order_id
WHERE o.status = 'paid'
GROUP BY 1
ORDER BY 1;
