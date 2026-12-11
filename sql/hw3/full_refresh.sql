BEGIN ISOLATION LEVEL REPEATABLE READ;

-- блокируем параллельное обновление витрины
LOCK TABLE dm.sales_snapshot IN EXCLUSIVE MODE;

-- сохраняем актуальное состояние продаж
TRUNCATE TABLE dm.sales_snapshot;

INSERT INTO dm.sales_snapshot
SELECT *
FROM dm.sales_detail;

-- полностью пересчитываем агрегаты
TRUNCATE TABLE dm.daily_sales;

INSERT INTO dm.daily_sales
SELECT
    sale_date,
    category,
    SUM(revenue),
    SUM(quantity),
    COUNT(DISTINCT order_id)
FROM dm.sales_snapshot
GROUP BY sale_date, category;

COMMIT;
