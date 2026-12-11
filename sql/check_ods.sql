SELECT 'item_order_reference' AS rule, count(*) AS violations
FROM ods.order_items i LEFT JOIN ods.orders o USING (order_id) WHERE o.order_id IS NULL
UNION ALL
SELECT 'item_product_reference', count(*)
FROM ods.order_items i LEFT JOIN ods.products p USING (product_id) WHERE p.product_id IS NULL
UNION ALL
SELECT 'history_current_matches_product', count(*)
FROM ods.products p FULL JOIN (SELECT * FROM ods.product_history WHERE is_current) h USING (product_id)
WHERE p.product_id IS NULL OR h.product_id IS NULL
   OR (p.product_name, p.category, p.price) IS DISTINCT FROM (h.product_name, h.category, h.price)
UNION ALL
SELECT 'history_overlap_or_gap', count(*) FROM (
    SELECT *, lead(valid_from) OVER (PARTITION BY product_id ORDER BY valid_from) AS next_from
    FROM ods.product_history
) h WHERE (next_from IS NOT NULL AND valid_to IS DISTINCT FROM next_from)
       OR (next_from IS NULL AND NOT is_current)
UNION ALL
SELECT 'history_unknown_product', count(*)
FROM ods.product_history h LEFT JOIN ods.products p USING (product_id) WHERE p.product_id IS NULL;
