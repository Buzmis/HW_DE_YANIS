-- создаем отдельного пользователя для дашборда
SELECT 'CREATE ROLE bi_reader LOGIN'
WHERE NOT EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'bi_reader'
)
\gexec

ALTER ROLE bi_reader PASSWORD :'bi_password';

GRANT CONNECT ON DATABASE shop TO bi_reader;
GRANT USAGE ON SCHEMA dm TO bi_reader;

-- разрешаем только чтение аналитических витрин
GRANT SELECT ON dm.sales_detail TO bi_reader;
GRANT SELECT ON dm.daily_sales TO bi_reader;
