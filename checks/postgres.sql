-- Проверка источника №2 (PostgreSQL).
-- docker compose exec postgres psql -U postgres -d petshop -f postgres.sql

SELECT source_file, count(*) AS rows, min(id), max(id), sum(sale_total_price) AS revenue
FROM mock_data GROUP BY source_file ORDER BY source_file;

-- Анализ ключей: id повторяются между файлами, email уникальны
SELECT count(*) AS rows, count(DISTINCT id) AS ids, count(DISTINCT customer_email) AS customers,
       count(DISTINCT seller_email) AS sellers, count(DISTINCT store_email) AS stores,
       count(DISTINCT supplier_email) AS suppliers
FROM mock_data;
