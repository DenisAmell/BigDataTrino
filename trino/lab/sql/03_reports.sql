-- =====================================================================
-- 03. Звезда -> 6 витрин в ClickHouse (схема reports, одна таблица на витрину)
--
-- Топы читаются по колонкам *_rank (row_number: ничьи разрешаются вторичной
-- метрикой и ключом), распределения - по агрегатам category_* / country_* /
-- city_*, тренды - по колонкам сравнения периодов.
-- Скрипт пересоздаёт таблицы, его можно запускать повторно.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS clickhouse.reports;

-- ---------------------------------------------------------------------
-- 1. Витрина продаж по продуктам
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_product_sales;

CREATE TABLE clickhouse.reports.report_product_sales (
    product_key        INTEGER NOT NULL,
    product_name       VARCHAR,
    category           VARCHAR,
    pet_category       VARCHAR,
    brand              VARCHAR,
    price              DECIMAL(10, 2),
    orders_count       BIGINT NOT NULL,
    total_quantity     BIGINT NOT NULL,
    total_revenue      DECIMAL(18, 2) NOT NULL,
    avg_rating         DECIMAL(3, 1),
    reviews_count      INTEGER,
    quantity_rank      BIGINT NOT NULL,          -- топ-10 самых продаваемых: <= 10
    revenue_rank       BIGINT NOT NULL,
    category_revenue   DECIMAL(18, 2) NOT NULL,  -- общая выручка категории
    category_quantity  BIGINT NOT NULL,
    category_share_pct DOUBLE                    -- доля товара в выручке категории, %
)
WITH (engine = 'MergeTree', order_by = ARRAY['product_key']);

INSERT INTO clickhouse.reports.report_product_sales
WITH sales AS (
    SELECT product_key,
           count(*)                                    AS orders_count,
           sum(CAST(quantity AS BIGINT))               AS total_quantity,
           CAST(sum(total_price) AS DECIMAL(18, 2))    AS total_revenue
    FROM clickhouse.star.fact_sales
    GROUP BY product_key
),
base AS (
    SELECT p.product_key, p.product_name, p.category, p.pet_category, p.brand, p.price,
           coalesce(s.orders_count, 0)                          AS orders_count,
           coalesce(s.total_quantity, 0)                        AS total_quantity,
           coalesce(s.total_revenue, CAST(0 AS DECIMAL(18, 2))) AS total_revenue,
           p.rating, p.reviews
    FROM clickhouse.star.dim_product p
    LEFT JOIN sales s ON s.product_key = p.product_key
),
ranked AS (
    SELECT b.*,
           row_number() OVER (ORDER BY total_quantity DESC, total_revenue DESC, product_key) AS quantity_rank,
           row_number() OVER (ORDER BY total_revenue DESC, total_quantity DESC, product_key) AS revenue_rank,
           CAST(sum(total_revenue) OVER (PARTITION BY category) AS DECIMAL(18, 2))           AS category_revenue,
           sum(total_quantity) OVER (PARTITION BY category)                                  AS category_quantity
    FROM base b
)
SELECT product_key, product_name, category, pet_category, brand, price,
       orders_count, total_quantity, total_revenue,
       rating, reviews,
       quantity_rank, revenue_rank, category_revenue, category_quantity,
       round(CAST(total_revenue AS DOUBLE) * 100 / nullif(CAST(category_revenue AS DOUBLE), 0), 4)
FROM ranked;

-- ---------------------------------------------------------------------
-- 2. Витрина продаж по клиентам
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_customer_sales;

CREATE TABLE clickhouse.reports.report_customer_sales (
    customer_key          INTEGER NOT NULL,
    first_name            VARCHAR,
    last_name             VARCHAR,
    email                 VARCHAR NOT NULL,
    age                   INTEGER,
    country               VARCHAR,
    orders_count          BIGINT NOT NULL,
    total_quantity        BIGINT NOT NULL,
    total_spent           DECIMAL(18, 2) NOT NULL,
    avg_check             DECIMAL(18, 2),           -- средний чек клиента
    spent_rank            BIGINT NOT NULL,          -- топ-10 клиентов: <= 10
    country_customers     BIGINT NOT NULL,          -- клиентов в стране
    country_customers_pct DOUBLE NOT NULL,          -- доля страны среди всех клиентов, %
    country_total_spent   DECIMAL(18, 2) NOT NULL
)
WITH (engine = 'MergeTree', order_by = ARRAY['customer_key']);

INSERT INTO clickhouse.reports.report_customer_sales
WITH sales AS (
    SELECT customer_key,
           count(*)                                    AS orders_count,
           sum(CAST(quantity AS BIGINT))               AS total_quantity,
           CAST(sum(total_price) AS DECIMAL(18, 2))    AS total_spent
    FROM clickhouse.star.fact_sales
    GROUP BY customer_key
),
base AS (
    SELECT c.customer_key, c.first_name, c.last_name, c.email, c.age, c.country,
           coalesce(s.orders_count, 0)                        AS orders_count,
           coalesce(s.total_quantity, 0)                      AS total_quantity,
           coalesce(s.total_spent, CAST(0 AS DECIMAL(18, 2))) AS total_spent
    FROM clickhouse.star.dim_customer c
    LEFT JOIN sales s ON s.customer_key = c.customer_key
)
SELECT customer_key, first_name, last_name, email, age, country,
       orders_count, total_quantity, total_spent,
       CAST(total_spent / nullif(orders_count, 0) AS DECIMAL(18, 2)),
       row_number() OVER (ORDER BY total_spent DESC, customer_key),
       count(*) OVER (PARTITION BY country),
       round(count(*) OVER (PARTITION BY country) * 1e2 / count(*) OVER (), 4),
       CAST(sum(total_spent) OVER (PARTITION BY country) AS DECIMAL(18, 2))
FROM base;

-- ---------------------------------------------------------------------
-- 3. Витрина продаж по времени (строка = месяц)
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_time_sales;

CREATE TABLE clickhouse.reports.report_time_sales (
    year                 INTEGER NOT NULL,
    month                INTEGER NOT NULL,
    quarter              INTEGER NOT NULL,
    month_name           VARCHAR NOT NULL,
    year_month           VARCHAR NOT NULL,         -- YYYY-MM
    orders_count         BIGINT NOT NULL,
    total_quantity       BIGINT NOT NULL,
    revenue              DECIMAL(18, 2) NOT NULL,
    avg_order_value      DECIMAL(18, 2) NOT NULL,  -- средний размер заказа, деньги
    avg_items_per_order  DOUBLE NOT NULL,          -- средний размер заказа, штуки
    prev_month_revenue   DECIMAL(18, 2),
    mom_change_pct       DOUBLE,                   -- к предыдущему месяцу, %
    prev_year_revenue    DECIMAL(18, 2),           -- тот же месяц год назад
    yoy_change_pct       DOUBLE,
    quarter_revenue      DECIMAL(18, 2) NOT NULL,
    prev_quarter_revenue DECIMAL(18, 2),
    qoq_change_pct       DOUBLE,                   -- квартал к предыдущему кварталу, %
    year_revenue         DECIMAL(18, 2) NOT NULL,
    year_orders          BIGINT NOT NULL,
    year_avg_order_value DECIMAL(18, 2) NOT NULL,
    ytd_revenue          DECIMAL(18, 2) NOT NULL,  -- нарастающим итогом с начала года
    share_of_year_pct    DOUBLE NOT NULL,
    revenue_rank         BIGINT NOT NULL           -- 1 = самый прибыльный месяц
)
WITH (engine = 'MergeTree', order_by = ARRAY['year', 'month']);

INSERT INTO clickhouse.reports.report_time_sales
WITH monthly AS (
    SELECT d.year, d.month, d.quarter, d.month_name,
           count(*)                                    AS orders_count,
           sum(CAST(f.quantity AS BIGINT))             AS total_quantity,
           CAST(sum(f.total_price) AS DECIMAL(18, 2))  AS revenue
    FROM clickhouse.star.fact_sales f
    JOIN clickhouse.star.dim_date d ON d.date_key = f.date_key
    GROUP BY d.year, d.month, d.quarter, d.month_name
),
quarterly AS (
    SELECT year, quarter, quarter_revenue,
           lag(quarter_revenue) OVER (ORDER BY year, quarter) AS prev_quarter_revenue
    FROM (
        SELECT year, quarter, CAST(sum(revenue) AS DECIMAL(18, 2)) AS quarter_revenue
        FROM monthly
        GROUP BY year, quarter
    )
),
trends AS (
    SELECT m.*,
           lag(m.revenue) OVER (ORDER BY m.year, m.month)                              AS prev_month_revenue,
           lag(m.revenue) OVER (PARTITION BY m.month ORDER BY m.year)                  AS prev_year_revenue,
           q.quarter_revenue,
           q.prev_quarter_revenue,
           CAST(sum(m.revenue) OVER (PARTITION BY m.year) AS DECIMAL(18, 2))           AS year_revenue,
           sum(m.orders_count) OVER (PARTITION BY m.year)                              AS year_orders,
           CAST(sum(m.revenue) OVER (PARTITION BY m.year ORDER BY m.month
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS DECIMAL(18, 2))   AS ytd_revenue,
           row_number() OVER (ORDER BY m.revenue DESC, m.year, m.month)                AS revenue_rank
    FROM monthly m
    JOIN quarterly q ON q.year = m.year AND q.quarter = m.quarter
)
SELECT year, month, quarter, month_name,
       format('%04d-%02d', year, month),
       orders_count, total_quantity, revenue,
       CAST(revenue / orders_count AS DECIMAL(18, 2)),
       round(CAST(total_quantity AS DOUBLE) / orders_count, 2),
       prev_month_revenue,
       round(CAST(revenue - prev_month_revenue AS DOUBLE) * 100 / CAST(prev_month_revenue AS DOUBLE), 2),
       prev_year_revenue,
       round(CAST(revenue - prev_year_revenue AS DOUBLE) * 100 / CAST(prev_year_revenue AS DOUBLE), 2),
       quarter_revenue,
       prev_quarter_revenue,
       round(CAST(quarter_revenue - prev_quarter_revenue AS DOUBLE) * 100 / CAST(prev_quarter_revenue AS DOUBLE), 2),
       year_revenue, year_orders,
       CAST(year_revenue / year_orders AS DECIMAL(18, 2)),
       ytd_revenue,
       round(CAST(revenue AS DOUBLE) * 100 / CAST(year_revenue AS DOUBLE), 2),
       revenue_rank
FROM trends;

-- ---------------------------------------------------------------------
-- 4. Витрина продаж по магазинам
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_store_sales;

CREATE TABLE clickhouse.reports.report_store_sales (
    store_key       INTEGER NOT NULL,
    store_name      VARCHAR,
    email           VARCHAR NOT NULL,
    city            VARCHAR,
    state           VARCHAR,
    country         VARCHAR,
    orders_count    BIGINT NOT NULL,
    total_quantity  BIGINT NOT NULL,
    revenue         DECIMAL(18, 2) NOT NULL,
    avg_check       DECIMAL(18, 2),           -- средний чек магазина
    revenue_rank    BIGINT NOT NULL,          -- топ-5 магазинов: <= 5
    city_orders     BIGINT NOT NULL,
    city_revenue    DECIMAL(18, 2) NOT NULL,
    country_stores  BIGINT NOT NULL,
    country_orders  BIGINT NOT NULL,
    country_revenue DECIMAL(18, 2) NOT NULL
)
WITH (engine = 'MergeTree', order_by = ARRAY['store_key']);

INSERT INTO clickhouse.reports.report_store_sales
WITH sales AS (
    SELECT store_key,
           count(*)                                    AS orders_count,
           sum(CAST(quantity AS BIGINT))               AS total_quantity,
           CAST(sum(total_price) AS DECIMAL(18, 2))    AS revenue
    FROM clickhouse.star.fact_sales
    GROUP BY store_key
),
base AS (
    SELECT st.store_key, st.store_name, st.email, st.city, st.state, st.country,
           coalesce(s.orders_count, 0)                    AS orders_count,
           coalesce(s.total_quantity, 0)                  AS total_quantity,
           coalesce(s.revenue, CAST(0 AS DECIMAL(18, 2))) AS revenue
    FROM clickhouse.star.dim_store st
    LEFT JOIN sales s ON s.store_key = st.store_key
)
SELECT store_key, store_name, email, city, state, country,
       orders_count, total_quantity, revenue,
       CAST(revenue / nullif(orders_count, 0) AS DECIMAL(18, 2)),
       row_number() OVER (ORDER BY revenue DESC, store_key),
       sum(orders_count) OVER (PARTITION BY country, city),
       CAST(sum(revenue) OVER (PARTITION BY country, city) AS DECIMAL(18, 2)),
       count(*) OVER (PARTITION BY country),
       sum(orders_count) OVER (PARTITION BY country),
       CAST(sum(revenue) OVER (PARTITION BY country) AS DECIMAL(18, 2))
FROM base;

-- ---------------------------------------------------------------------
-- 5. Витрина продаж по поставщикам
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_supplier_sales;

CREATE TABLE clickhouse.reports.report_supplier_sales (
    supplier_key      INTEGER NOT NULL,
    supplier_name     VARCHAR,
    email             VARCHAR NOT NULL,
    contact_name      VARCHAR,
    city              VARCHAR,
    country           VARCHAR,
    products_count    BIGINT NOT NULL,
    orders_count      BIGINT NOT NULL,
    total_quantity    BIGINT NOT NULL,
    revenue           DECIMAL(18, 2) NOT NULL,
    avg_product_price DECIMAL(10, 2),           -- по уникальным товарам поставщика
    revenue_rank      BIGINT NOT NULL,          -- топ-5 поставщиков: <= 5
    country_suppliers BIGINT NOT NULL,
    country_orders    BIGINT NOT NULL,
    country_quantity  BIGINT NOT NULL,
    country_revenue   DECIMAL(18, 2) NOT NULL
)
WITH (engine = 'MergeTree', order_by = ARRAY['supplier_key']);

INSERT INTO clickhouse.reports.report_supplier_sales
WITH sales AS (
    SELECT supplier_key,
           count(*)                                    AS orders_count,
           sum(CAST(quantity AS BIGINT))               AS total_quantity,
           CAST(sum(total_price) AS DECIMAL(18, 2))    AS revenue
    FROM clickhouse.star.fact_sales
    GROUP BY supplier_key
),
prices AS (
    -- средняя цена - по уникальным товарам поставщика, а не по продажам
    SELECT sp.supplier_key,
           count(*)                             AS products_count,
           CAST(avg(p.price) AS DECIMAL(10, 2)) AS avg_product_price
    FROM (SELECT DISTINCT supplier_key, product_key FROM clickhouse.star.fact_sales) sp
    JOIN clickhouse.star.dim_product p ON p.product_key = sp.product_key
    GROUP BY sp.supplier_key
),
base AS (
    SELECT sup.supplier_key, sup.supplier_name, sup.email, sup.contact_name, sup.city, sup.country,
           coalesce(pr.products_count, 0)                 AS products_count,
           coalesce(s.orders_count, 0)                    AS orders_count,
           coalesce(s.total_quantity, 0)                  AS total_quantity,
           coalesce(s.revenue, CAST(0 AS DECIMAL(18, 2))) AS revenue,
           pr.avg_product_price
    FROM clickhouse.star.dim_supplier sup
    LEFT JOIN sales s   ON s.supplier_key = sup.supplier_key
    LEFT JOIN prices pr ON pr.supplier_key = sup.supplier_key
)
SELECT supplier_key, supplier_name, email, contact_name, city, country,
       products_count, orders_count, total_quantity, revenue, avg_product_price,
       row_number() OVER (ORDER BY revenue DESC, supplier_key),
       count(*) OVER (PARTITION BY country),
       sum(orders_count) OVER (PARTITION BY country),
       sum(total_quantity) OVER (PARTITION BY country),
       CAST(sum(revenue) OVER (PARTITION BY country) AS DECIMAL(18, 2))
FROM base;

-- ---------------------------------------------------------------------
-- 6. Витрина качества продукции
-- ---------------------------------------------------------------------

DROP TABLE IF EXISTS clickhouse.reports.report_product_quality;

CREATE TABLE clickhouse.reports.report_product_quality (
    product_key           INTEGER NOT NULL,
    product_name          VARCHAR,
    category              VARCHAR,
    brand                 VARCHAR,
    rating                DECIMAL(3, 1),
    reviews_count         INTEGER,
    orders_count          BIGINT NOT NULL,
    total_quantity        BIGINT NOT NULL,
    revenue               DECIMAL(18, 2) NOT NULL,
    rating_rank_desc      BIGINT NOT NULL,   -- 1 = наивысший рейтинг
    rating_rank_asc       BIGINT NOT NULL,   -- 1 = наименьший рейтинг
    reviews_rank          BIGINT NOT NULL,   -- 1 = больше всего отзывов
    category_avg_rating   DOUBLE,
    category_reviews      BIGINT,
    corr_rating_quantity  DOUBLE,            -- корреляция Пирсона по всем товарам
    corr_rating_revenue   DOUBLE,
    corr_reviews_quantity DOUBLE
)
WITH (engine = 'MergeTree', order_by = ARRAY['product_key']);

INSERT INTO clickhouse.reports.report_product_quality
WITH sales AS (
    SELECT product_key,
           count(*)                                    AS orders_count,
           sum(CAST(quantity AS BIGINT))               AS total_quantity,
           CAST(sum(total_price) AS DECIMAL(18, 2))    AS revenue
    FROM clickhouse.star.fact_sales
    GROUP BY product_key
),
base AS (
    SELECT p.product_key, p.product_name, p.category, p.brand, p.rating,
           p.reviews                                      AS reviews_count,
           coalesce(s.orders_count, 0)                    AS orders_count,
           coalesce(s.total_quantity, 0)                  AS total_quantity,
           coalesce(s.revenue, CAST(0 AS DECIMAL(18, 2))) AS revenue
    FROM clickhouse.star.dim_product p
    LEFT JOIN sales s ON s.product_key = p.product_key
),
correlations AS (
    SELECT round(corr(CAST(total_quantity AS DOUBLE), CAST(rating AS DOUBLE)), 4)        AS corr_rating_quantity,
           round(corr(CAST(revenue AS DOUBLE), CAST(rating AS DOUBLE)), 4)               AS corr_rating_revenue,
           round(corr(CAST(total_quantity AS DOUBLE), CAST(reviews_count AS DOUBLE)), 4) AS corr_reviews_quantity
    FROM base
)
SELECT b.product_key, b.product_name, b.category, b.brand, b.rating, b.reviews_count,
       b.orders_count, b.total_quantity, b.revenue,
       row_number() OVER (ORDER BY b.rating DESC NULLS LAST, b.reviews_count DESC NULLS LAST, b.product_key),
       row_number() OVER (ORDER BY b.rating ASC NULLS LAST, b.reviews_count DESC NULLS LAST, b.product_key),
       row_number() OVER (ORDER BY b.reviews_count DESC NULLS LAST, b.rating DESC NULLS LAST, b.product_key),
       round(avg(CAST(b.rating AS DOUBLE)) OVER (PARTITION BY b.category), 2),
       sum(CAST(b.reviews_count AS BIGINT)) OVER (PARTITION BY b.category),
       c.corr_rating_quantity, c.corr_rating_revenue, c.corr_reviews_quantity
FROM base b
CROSS JOIN correlations c;
