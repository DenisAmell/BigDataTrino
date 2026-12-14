-- Проверка источника №1, звезды и витрин средствами ClickHouse.
-- docker compose exec clickhouse clickhouse-client -u trino --password trino --queries-file clickhouse.sql

-- Источник №1
SELECT source_file, count() AS rows, min(id), max(id), sum(sale_total_price) AS revenue
FROM petshop.mock_data GROUP BY source_file ORDER BY source_file FORMAT PrettyCompact;

-- Все таблицы и число строк
SELECT database, name, engine, total_rows FROM system.tables
WHERE database IN ('petshop', 'staging', 'star', 'reports') ORDER BY database, name FORMAT PrettyCompact;

-- 1. Продукты: топ-10 самых продаваемых
SELECT quantity_rank, product_key, product_name, category, brand, total_quantity, total_revenue
FROM reports.report_product_sales ORDER BY quantity_rank LIMIT 10 FORMAT PrettyCompact;

-- 1. Продукты: выручка по категориям (check_sum - пересчёт по строкам витрины)
SELECT category, any(category_revenue) AS revenue, sum(total_revenue) AS check_sum,
       any(category_quantity) AS quantity
FROM reports.report_product_sales GROUP BY category ORDER BY revenue DESC FORMAT PrettyCompact;

-- 1. Продукты: рейтинг и число отзывов каждого продукта
SELECT product_key, product_name, brand, avg_rating, reviews_count
FROM reports.report_product_sales ORDER BY product_key LIMIT 5 FORMAT PrettyCompact;

-- 2. Клиенты: топ-10 по сумме покупок
SELECT spent_rank, first_name, last_name, country, total_spent, orders_count, avg_check
FROM reports.report_customer_sales ORDER BY spent_rank LIMIT 10 FORMAT PrettyCompact;

-- 2. Клиенты: распределение по странам
SELECT country, any(country_customers) AS customers, any(country_customers_pct) AS pct,
       any(country_total_spent) AS spent
FROM reports.report_customer_sales GROUP BY country ORDER BY customers DESC LIMIT 10 FORMAT PrettyCompact;

-- 2. Клиенты: средний чек каждого клиента
SELECT customer_key, first_name, last_name, orders_count, avg_check
FROM reports.report_customer_sales ORDER BY customer_key LIMIT 5 FORMAT PrettyCompact;

-- 3. Время: месячные тренды и средний размер заказа
SELECT year_month, orders_count, revenue, avg_order_value, avg_items_per_order,
       prev_month_revenue, mom_change_pct, ytd_revenue, share_of_year_pct, revenue_rank
FROM reports.report_time_sales ORDER BY year, month FORMAT PrettyCompact;

-- 3. Время: сравнение кварталов
SELECT year, quarter, any(quarter_revenue) AS revenue, any(prev_quarter_revenue) AS prev_revenue,
       any(qoq_change_pct) AS qoq_pct
FROM reports.report_time_sales GROUP BY year, quarter ORDER BY year, quarter FORMAT PrettyCompact;

-- 3. Время: годовой тренд
SELECT year, any(year_revenue) AS revenue, any(year_orders) AS orders,
       any(year_avg_order_value) AS avg_order
FROM reports.report_time_sales GROUP BY year ORDER BY year FORMAT PrettyCompact;

-- 4. Магазины: топ-5 по выручке и средний чек
SELECT revenue_rank, store_name, city, country, revenue, avg_check
FROM reports.report_store_sales ORDER BY revenue_rank LIMIT 5 FORMAT PrettyCompact;

-- 4. Магазины: распределение продаж по странам и городам
SELECT country, any(country_stores) AS stores, any(country_orders) AS orders,
       any(country_revenue) AS revenue
FROM reports.report_store_sales GROUP BY country ORDER BY revenue DESC LIMIT 10 FORMAT PrettyCompact;

SELECT country, city, any(city_orders) AS orders, any(city_revenue) AS revenue
FROM reports.report_store_sales GROUP BY country, city ORDER BY revenue DESC LIMIT 10 FORMAT PrettyCompact;

-- 5. Поставщики: топ-5 по выручке и средняя цена товаров
SELECT revenue_rank, supplier_name, contact_name, country, revenue, avg_product_price, products_count
FROM reports.report_supplier_sales ORDER BY revenue_rank LIMIT 5 FORMAT PrettyCompact;

-- 5. Поставщики: распределение продаж по странам
SELECT country, any(country_suppliers) AS suppliers, any(country_quantity) AS quantity,
       any(country_revenue) AS revenue
FROM reports.report_supplier_sales GROUP BY country ORDER BY revenue DESC LIMIT 10 FORMAT PrettyCompact;

-- 6. Качество: наивысший и наименьший рейтинг
SELECT rating_rank_desc, product_key, product_name, brand, rating, reviews_count
FROM reports.report_product_quality ORDER BY rating_rank_desc LIMIT 5 FORMAT PrettyCompact;

SELECT rating_rank_asc, product_key, product_name, brand, rating, reviews_count
FROM reports.report_product_quality ORDER BY rating_rank_asc LIMIT 5 FORMAT PrettyCompact;

-- 6. Качество: корреляция рейтинга и продаж (recheck - пересчёт средствами ClickHouse)
SELECT any(corr_rating_quantity) AS rating_quantity,
       round(corr(toFloat64(total_quantity), toFloat64(assumeNotNull(rating))), 4) AS recheck,
       any(corr_rating_revenue) AS rating_revenue, any(corr_reviews_quantity) AS reviews_quantity
FROM reports.report_product_quality FORMAT PrettyCompact;

-- 6. Качество: больше всего отзывов
SELECT reviews_rank, product_key, product_name, brand, reviews_count, rating
FROM reports.report_product_quality ORDER BY reviews_rank LIMIT 5 FORMAT PrettyCompact;
