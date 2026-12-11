-- закрытие и вставка выполняются в одной транзакции Python
UPDATE ods.product_history h
SET valid_to = p.updated_at, is_current = false
FROM ods.products p
WHERE p.batch_id = %(batch_id)s AND h.product_id = p.product_id AND h.is_current
  AND (h.product_name, h.category, h.price) IS DISTINCT FROM (p.product_name, p.category, p.price);

INSERT INTO ods.product_history(product_id, product_name, category, price, valid_from, valid_to, is_current, batch_id)
SELECT p.product_id, p.product_name, p.category, p.price, p.updated_at, NULL, true, p.batch_id
FROM ods.products p
WHERE p.batch_id = %(batch_id)s
  AND NOT EXISTS (SELECT 1 FROM ods.product_history h WHERE h.product_id = p.product_id AND h.is_current);
