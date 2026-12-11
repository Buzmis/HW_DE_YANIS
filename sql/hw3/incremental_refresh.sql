BEGIN ISOLATION LEVEL REPEATABLE READ;

LOCK TABLE dm.sales_snapshot IN EXCLUSIVE MODE;

-- получаем актуальные данные
CREATE TEMP TABLE current_sales ON COMMIT DROP AS
SELECT *
FROM dm.sales_detail;

ALTER TABLE current_sales
ADD PRIMARY KEY (order_id, line_no);

-- находим новые, измененные и удаленные позиции
CREATE TEMP TABLE changed_lines ON COMMIT DROP AS
SELECT
    COALESCE(c.order_id, s.order_id) AS order_id,
    COALESCE(c.line_no, s.line_no) AS line_no,
    s.sale_date AS old_date,
    s.category AS old_category,
    c.sale_date AS new_date,
    c.category AS new_category
FROM current_sales c
FULL JOIN dm.sales_snapshot s
    ON c.order_id = s.order_id
    AND c.line_no = s.line_no
WHERE c IS DISTINCT FROM s;

-- определяем группы, которые нужно пересчитать
CREATE TEMP TABLE affected_groups ON COMMIT DROP AS
SELECT old_date AS sale_date, old_category AS category
FROM changed_lines
WHERE old_date IS NOT NULL

UNION

SELECT new_date, new_category
FROM changed_lines
WHERE new_date IS NOT NULL;

-- выводим информацию об изменениях
SELECT COUNT(*) AS changed_lines_count
FROM changed_lines;

SELECT COUNT(*) AS affected_groups_count
FROM affected_groups;

SELECT *
FROM affected_groups
ORDER BY sale_date, category;

-- удаляем старые версии измененных позиций
DELETE FROM dm.sales_snapshot s
USING changed_lines c
WHERE s.order_id = c.order_id
    AND s.line_no = c.line_no;

-- сохраняем новые версии позиций
INSERT INTO dm.sales_snapshot
SELECT c.*
FROM current_sales c
JOIN changed_lines d
    ON c.order_id = d.order_id
    AND c.line_no = d.line_no;

-- удаляем только затронутые агрегаты
DELETE FROM dm.daily_sales d
USING affected_groups a
WHERE d.sale_date = a.sale_date
    AND d.category = a.category;

-- пересчитываем только затронутые группы
INSERT INTO dm.daily_sales
SELECT
    s.sale_date,
    s.category,
    SUM(s.revenue),
    SUM(s.quantity),
    COUNT(DISTINCT s.order_id)
FROM dm.sales_snapshot s
JOIN affected_groups a
    ON s.sale_date = a.sale_date
    AND s.category = a.category
GROUP BY s.sale_date, s.category;

COMMIT;
