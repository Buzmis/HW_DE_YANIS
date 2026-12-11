DO $$
BEGIN

    IF EXISTS (
        WITH before_optimization AS (
            SELECT
                category,
                SUM(revenue) AS revenue,
                SUM(quantity) AS items_sold
            FROM dm.sales_detail
            GROUP BY category
        ),
        after_optimization AS (
            SELECT
                category,
                SUM(revenue) AS revenue,
                SUM(items_sold) AS items_sold
            FROM dm.daily_sales
            GROUP BY category
        )
        (
            SELECT * FROM before_optimization
            EXCEPT ALL
            SELECT * FROM after_optimization
        )
        UNION ALL
        (
            SELECT * FROM after_optimization
            EXCEPT ALL
            SELECT * FROM before_optimization
        )
    ) THEN
        RAISE EXCEPTION 'optimization results mismatch';
    END IF;

    RAISE NOTICE 'optimization results are identical';

END
$$;
