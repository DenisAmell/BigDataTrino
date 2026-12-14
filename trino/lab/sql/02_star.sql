-- =====================================================================
-- 02. Transform + Load: staging.mock_data -> модель "звезда" в ClickHouse
--
--                    dim_date
--                       |
--   dim_customer --- fact_sales --- dim_product
--                    /  |   \
--          dim_seller   |    dim_supplier
--                   dim_store
--
-- Естественные ключи: email (покупатель, продавец, магазин, поставщик),
-- product_hash (товар), дата. Суррогатные ключи - row_number() по естественному
-- ключу, поэтому они воспроизводимы. Если естественный ключ встретится в
-- нескольких строках, берётся первая по sale_key (измерения типа SCD0).
-- Скрипт пересоздаёт таблицы, его можно запускать повторно.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS clickhouse.star;

DROP TABLE IF EXISTS clickhouse.star.fact_sales;
DROP TABLE IF EXISTS clickhouse.star.dim_date;
DROP TABLE IF EXISTS clickhouse.star.dim_customer;
DROP TABLE IF EXISTS clickhouse.star.dim_seller;
DROP TABLE IF EXISTS clickhouse.star.dim_store;
DROP TABLE IF EXISTS clickhouse.star.dim_supplier;
DROP TABLE IF EXISTS clickhouse.star.dim_product;

-- ---------------------------------------------------------------------
-- DDL
-- ---------------------------------------------------------------------

CREATE TABLE clickhouse.star.dim_date (
    date_key    INTEGER NOT NULL,      -- YYYYMMDD
    full_date   DATE NOT NULL,
    day         INTEGER NOT NULL,
    month       INTEGER NOT NULL,
    month_name  VARCHAR NOT NULL,
    quarter     INTEGER NOT NULL,
    year        INTEGER NOT NULL,
    day_of_week INTEGER NOT NULL,      -- 1 = понедельник ... 7 = воскресенье
    is_weekend  TINYINT NOT NULL       -- 0 / 1
)
WITH (engine = 'MergeTree', order_by = ARRAY['date_key']);

CREATE TABLE clickhouse.star.dim_customer (
    customer_key INTEGER NOT NULL,
    email        VARCHAR NOT NULL,
    first_name   VARCHAR,
    last_name    VARCHAR,
    age          INTEGER,
    country      VARCHAR,
    postal_code  VARCHAR,
    pet_type     VARCHAR,
    pet_name     VARCHAR,
    pet_breed    VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['customer_key']);

CREATE TABLE clickhouse.star.dim_seller (
    seller_key  INTEGER NOT NULL,
    email       VARCHAR NOT NULL,
    first_name  VARCHAR,
    last_name   VARCHAR,
    country     VARCHAR,
    postal_code VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['seller_key']);

CREATE TABLE clickhouse.star.dim_store (
    store_key  INTEGER NOT NULL,
    email      VARCHAR NOT NULL,
    store_name VARCHAR,
    location   VARCHAR,
    city       VARCHAR,
    state      VARCHAR,
    country    VARCHAR,
    phone      VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['store_key']);

CREATE TABLE clickhouse.star.dim_supplier (
    supplier_key  INTEGER NOT NULL,
    email         VARCHAR NOT NULL,
    supplier_name VARCHAR,
    contact_name  VARCHAR,
    phone         VARCHAR,
    address       VARCHAR,
    city          VARCHAR,
    country       VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['supplier_key']);

CREATE TABLE clickhouse.star.dim_product (
    product_key    INTEGER NOT NULL,
    product_hash   VARCHAR NOT NULL,   -- SHA-256 от полного набора атрибутов товара
    product_name   VARCHAR,
    category       VARCHAR,
    pet_category   VARCHAR,
    brand          VARCHAR,
    color          VARCHAR,
    size           VARCHAR,
    material       VARCHAR,
    price          DECIMAL(10, 2),
    stock_quantity INTEGER,
    weight         DECIMAL(8, 2),
    rating         DECIMAL(3, 1),
    reviews        INTEGER,
    release_date   DATE,
    expiry_date    DATE,
    description    VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['product_key']);

CREATE TABLE clickhouse.star.fact_sales (
    sale_key      BIGINT NOT NULL,
    date_key      INTEGER NOT NULL,
    customer_key  INTEGER NOT NULL,
    seller_key    INTEGER NOT NULL,
    product_key   INTEGER NOT NULL,
    store_key     INTEGER NOT NULL,
    supplier_key  INTEGER NOT NULL,
    quantity      INTEGER NOT NULL,
    unit_price    DECIMAL(10, 2),
    total_price   DECIMAL(12, 2) NOT NULL,
    source_system VARCHAR NOT NULL,    -- clickhouse / postgresql
    source_file   VARCHAR NOT NULL,
    source_id     INTEGER NOT NULL
)
WITH (engine = 'MergeTree', order_by = ARRAY['date_key', 'sale_key']);

-- ---------------------------------------------------------------------
-- Измерения
-- ---------------------------------------------------------------------

INSERT INTO clickhouse.star.dim_date
SELECT
    CAST(date_format(full_date, '%Y%m%d') AS INTEGER),
    full_date,
    CAST(day(full_date) AS INTEGER),
    CAST(month(full_date) AS INTEGER),
    date_format(full_date, '%M'),
    CAST(quarter(full_date) AS INTEGER),
    CAST(year(full_date) AS INTEGER),
    CAST(day_of_week(full_date) AS INTEGER),
    CAST(if(day_of_week(full_date) >= 6, 1, 0) AS TINYINT)
FROM (SELECT DISTINCT sale_date AS full_date FROM clickhouse.staging.mock_data);

INSERT INTO clickhouse.star.dim_customer
SELECT
    CAST(row_number() OVER (ORDER BY customer_email) AS INTEGER),
    customer_email, customer_first_name, customer_last_name, customer_age,
    customer_country, customer_postal_code, customer_pet_type, customer_pet_name,
    customer_pet_breed
FROM (
    SELECT *, row_number() OVER (PARTITION BY customer_email ORDER BY sale_key) AS rn
    FROM clickhouse.staging.mock_data
)
WHERE rn = 1;

INSERT INTO clickhouse.star.dim_seller
SELECT
    CAST(row_number() OVER (ORDER BY seller_email) AS INTEGER),
    seller_email, seller_first_name, seller_last_name, seller_country, seller_postal_code
FROM (
    SELECT *, row_number() OVER (PARTITION BY seller_email ORDER BY sale_key) AS rn
    FROM clickhouse.staging.mock_data
)
WHERE rn = 1;

INSERT INTO clickhouse.star.dim_store
SELECT
    CAST(row_number() OVER (ORDER BY store_email) AS INTEGER),
    store_email, store_name, store_location, store_city, store_state, store_country,
    store_phone
FROM (
    SELECT *, row_number() OVER (PARTITION BY store_email ORDER BY sale_key) AS rn
    FROM clickhouse.staging.mock_data
)
WHERE rn = 1;

INSERT INTO clickhouse.star.dim_supplier
SELECT
    CAST(row_number() OVER (ORDER BY supplier_email) AS INTEGER),
    supplier_email, supplier_name, supplier_contact, supplier_phone, supplier_address,
    supplier_city, supplier_country
FROM (
    SELECT *, row_number() OVER (PARTITION BY supplier_email ORDER BY sale_key) AS rn
    FROM clickhouse.staging.mock_data
)
WHERE rn = 1;

INSERT INTO clickhouse.star.dim_product
SELECT
    CAST(row_number() OVER (ORDER BY product_hash) AS INTEGER),
    product_hash, product_name, product_category, pet_category, product_brand,
    product_color, product_size, product_material, product_price, product_quantity,
    product_weight, product_rating, product_reviews, product_release_date,
    product_expiry_date, product_description
FROM (
    SELECT *, row_number() OVER (PARTITION BY product_hash ORDER BY sale_key) AS rn
    FROM clickhouse.staging.mock_data
)
WHERE rn = 1;

-- ---------------------------------------------------------------------
-- Факты
-- ---------------------------------------------------------------------

INSERT INTO clickhouse.star.fact_sales
SELECT
    m.sale_key,
    d.date_key,
    c.customer_key,
    s.seller_key,
    p.product_key,
    st.store_key,
    sup.supplier_key,
    m.sale_quantity,
    m.product_price,
    m.sale_total_price,
    m.source_system,
    m.source_file,
    m.source_id
FROM clickhouse.staging.mock_data m
JOIN clickhouse.star.dim_date     d   ON d.full_date    = m.sale_date
JOIN clickhouse.star.dim_customer c   ON c.email        = m.customer_email
JOIN clickhouse.star.dim_seller   s   ON s.email        = m.seller_email
JOIN clickhouse.star.dim_product  p   ON p.product_hash = m.product_hash
JOIN clickhouse.star.dim_store    st  ON st.email       = m.store_email
JOIN clickhouse.star.dim_supplier sup ON sup.email      = m.supplier_email;
