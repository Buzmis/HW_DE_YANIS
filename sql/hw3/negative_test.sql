BEGIN;

-- тут я намеренно изменяю выручку для проверки тестов
UPDATE dm.daily_sales
SET revenue = revenue + 100
WHERE sale_date = '2026-11-20'
    AND category = 'дом';


DO $$
BEGIN

    -- проверяем уникальность ключа
    IF EXISTS (
        SELECT order_id, line_no
        FROM dm.sales_detail
        GROUP BY order_id, line_no
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION 'duplicate keys';
    END IF;

    RAISE NOTICE 'test 1 passed - unique keys';

    -- проверяем обязательные поля и значения
    IF EXISTS (
        SELECT 1
        FROM dm.sales_detail
        WHERE order_id IS NULL
            OR line_no IS NULL
            OR product_id IS NULL
            OR sale_date IS NULL
            OR category IS NULL
            OR quantity IS NULL
            OR unit_price IS NULL
            OR revenue IS NULL
            OR quantity <= 0
            OR unit_price <= 0
            OR revenue <> quantity * unit_price
    ) THEN
        RAISE EXCEPTION 'invalid detail values';
    END IF;

    RAISE NOTICE 'test 2 passed - required fields';

    -- проверяем наличие исторической версии товара
    IF EXISTS (
        SELECT i.order_id, i.line_no
        FROM ods.order_items i
        JOIN ods.orders o
            ON i.order_id = o.order_id
        LEFT JOIN ods.product_history h
            ON i.product_id = h.product_id
            AND o.ordered_at >= h.valid_from
            AND (
                o.ordered_at < h.valid_to
                OR h.valid_to IS NULL
            )
        WHERE o.status = 'paid'
        GROUP BY i.order_id, i.line_no
        HAVING COUNT(h.product_id) <> 1
    ) THEN
        RAISE EXCEPTION 'invalid history coverage';
    END IF;

    RAISE NOTICE 'test 3 passed - history coverage';

    -- сверяем основные показатели с исходными данными
    IF (
        SELECT ROW(
            COUNT(*),
            COUNT(DISTINCT o.order_id),
            SUM(i.quantity),
            SUM(i.quantity * i.unit_price)
        )
        FROM ods.orders o
        JOIN ods.order_items i
            ON o.order_id = i.order_id
        WHERE o.status = 'paid'
    ) IS DISTINCT FROM (
        SELECT ROW(
            COUNT(*),
            COUNT(DISTINCT order_id),
            SUM(quantity),
            SUM(revenue)
        )
        FROM dm.sales_detail
    ) THEN
        RAISE EXCEPTION 'source metrics mismatch';
    END IF;

    RAISE NOTICE 'test 4 passed - source reconciliation';

    -- проверяем актуальность снимка
    IF EXISTS (
        (
            SELECT * FROM dm.sales_detail
            EXCEPT ALL
            SELECT * FROM dm.sales_snapshot
        )
        UNION ALL
        (
            SELECT * FROM dm.sales_snapshot
            EXCEPT ALL
            SELECT * FROM dm.sales_detail
        )
    ) THEN
        RAISE EXCEPTION 'snapshot mismatch';
    END IF;

    RAISE NOTICE 'test 5 passed - snapshot consistency';

    -- независимо пересчитываем агрегаты из деталей
    IF EXISTS (
        WITH expected AS (
            SELECT
                sale_date,
                category,
                SUM(revenue) AS revenue,
                SUM(quantity) AS items_sold,
                COUNT(DISTINCT order_id) AS orders_count
            FROM dm.sales_detail
            GROUP BY sale_date, category
        )
        SELECT 1
        FROM expected e
        FULL JOIN dm.daily_sales d
            ON e.sale_date = d.sale_date
            AND e.category = d.category
        WHERE e.sale_date IS NULL
            OR d.sale_date IS NULL
            OR e.revenue IS DISTINCT FROM d.revenue
            OR e.items_sold IS DISTINCT FROM d.items_sold
            OR e.orders_count IS DISTINCT FROM d.orders_count
    ) THEN
        RAISE EXCEPTION 'aggregate metrics mismatch';
    END IF;

    RAISE NOTICE 'test 6 passed - aggregate reconciliation';

END
$$;


ROLLBACK;
