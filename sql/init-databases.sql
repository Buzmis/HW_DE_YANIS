\getenv airflow_password AIRFLOW_DB_PASSWORD
\getenv shop_password SHOP_DB_PASSWORD
CREATE ROLE airflow LOGIN PASSWORD :'airflow_password';
CREATE ROLE shop LOGIN PASSWORD :'shop_password';
CREATE DATABASE airflow OWNER airflow;
CREATE DATABASE shop OWNER shop;
