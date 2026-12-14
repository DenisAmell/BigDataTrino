-- =====================================================================
-- 01. Extract + очистка: ClickHouse.mock_data UNION ALL PostgreSQL.mock_data
--     -> clickhouse.staging.mock_data (10 000 строк в едином формате)
--
--  * пустые строки: PostgreSQL при импорте CSV даёт NULL, ClickHouse - '';
--    приводим оба варианта к NULL, лишние пробелы по краям убираем;
--  * даты приходят строками M/D/YYYY -> DATE;
--  * id повторяется в каждом файле (1..1000), поэтому ключ продажи sale_key
--    строится по паре (source_file, id) и одинаков от запуска к запуску;
--  * у товара нет идентификатора -> product_hash = SHA-256 от всех его атрибутов.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS clickhouse.staging;

DROP TABLE IF EXISTS clickhouse.staging.mock_data;

CREATE TABLE clickhouse.staging.mock_data (
    sale_key             BIGINT NOT NULL,
    source_system        VARCHAR NOT NULL,
    source_file          VARCHAR NOT NULL,
    source_id            INTEGER NOT NULL,
    customer_first_name  VARCHAR,
    customer_last_name   VARCHAR,
    customer_age         INTEGER,
    customer_email       VARCHAR NOT NULL,
    customer_country     VARCHAR,
    customer_postal_code VARCHAR,
    customer_pet_type    VARCHAR,
    customer_pet_name    VARCHAR,
    customer_pet_breed   VARCHAR,
    seller_first_name    VARCHAR,
    seller_last_name     VARCHAR,
    seller_email         VARCHAR NOT NULL,
    seller_country       VARCHAR,
    seller_postal_code   VARCHAR,
    product_hash         VARCHAR NOT NULL,
    product_name         VARCHAR,
    product_category     VARCHAR,
    product_price        DECIMAL(10, 2),
    product_quantity     INTEGER,
    pet_category         VARCHAR,
    product_weight       DECIMAL(8, 2),
    product_color        VARCHAR,
    product_size         VARCHAR,
    product_brand        VARCHAR,
    product_material     VARCHAR,
    product_description  VARCHAR,
    product_rating       DECIMAL(3, 1),
    product_reviews      INTEGER,
    product_release_date DATE,
    product_expiry_date  DATE,
    sale_date            DATE NOT NULL,
    sale_quantity        INTEGER NOT NULL,
    sale_total_price     DECIMAL(12, 2) NOT NULL,
    store_name           VARCHAR,
    store_location       VARCHAR,
    store_city           VARCHAR,
    store_state          VARCHAR,
    store_country        VARCHAR,
    store_phone          VARCHAR,
    store_email          VARCHAR NOT NULL,
    supplier_name        VARCHAR,
    supplier_contact     VARCHAR,
    supplier_email       VARCHAR NOT NULL,
    supplier_phone       VARCHAR,
    supplier_address     VARCHAR,
    supplier_city        VARCHAR,
    supplier_country     VARCHAR
)
WITH (engine = 'MergeTree', order_by = ARRAY['sale_key']);

INSERT INTO clickhouse.staging.mock_data
WITH sources AS (
    SELECT 'clickhouse' AS source_system, source_file, id,
           customer_first_name, customer_last_name, customer_age, customer_email,
           customer_country, customer_postal_code, customer_pet_type, customer_pet_name,
           customer_pet_breed, seller_first_name, seller_last_name, seller_email,
           seller_country, seller_postal_code, product_name, product_category,
           product_price, product_quantity, pet_category, product_weight, product_color,
           product_size, product_brand, product_material, product_description,
           product_rating, product_reviews, product_release_date, product_expiry_date,
           sale_date, sale_quantity, sale_total_price, store_name, store_location,
           store_city, store_state, store_country, store_phone, store_email,
           supplier_name, supplier_contact, supplier_email, supplier_phone,
           supplier_address, supplier_city, supplier_country
    FROM clickhouse.petshop.mock_data
    UNION ALL
    SELECT 'postgresql' AS source_system, source_file, id,
           customer_first_name, customer_last_name, customer_age, customer_email,
           customer_country, customer_postal_code, customer_pet_type, customer_pet_name,
           customer_pet_breed, seller_first_name, seller_last_name, seller_email,
           seller_country, seller_postal_code, product_name, product_category,
           product_price, product_quantity, pet_category, product_weight, product_color,
           product_size, product_brand, product_material, product_description,
           product_rating, product_reviews, product_release_date, product_expiry_date,
           sale_date, sale_quantity, sale_total_price, store_name, store_location,
           store_city, store_state, store_country, store_phone, store_email,
           supplier_name, supplier_contact, supplier_email, supplier_phone,
           supplier_address, supplier_city, supplier_country
    FROM postgresql.public.mock_data
),
cleaned AS (
    SELECT
        source_system,
        source_file,
        id                                       AS source_id,
        nullif(trim(customer_first_name), '')    AS customer_first_name,
        nullif(trim(customer_last_name), '')     AS customer_last_name,
        customer_age,
        nullif(trim(customer_email), '')         AS customer_email,
        nullif(trim(customer_country), '')       AS customer_country,
        nullif(trim(customer_postal_code), '')   AS customer_postal_code,
        nullif(trim(customer_pet_type), '')      AS customer_pet_type,
        nullif(trim(customer_pet_name), '')      AS customer_pet_name,
        nullif(trim(customer_pet_breed), '')     AS customer_pet_breed,
        nullif(trim(seller_first_name), '')      AS seller_first_name,
        nullif(trim(seller_last_name), '')       AS seller_last_name,
        nullif(trim(seller_email), '')           AS seller_email,
        nullif(trim(seller_country), '')         AS seller_country,
        nullif(trim(seller_postal_code), '')     AS seller_postal_code,
        nullif(trim(product_name), '')           AS product_name,
        nullif(trim(product_category), '')       AS product_category,
        product_price,
        product_quantity,
        nullif(trim(pet_category), '')           AS pet_category,
        product_weight,
        nullif(trim(product_color), '')          AS product_color,
        nullif(trim(product_size), '')           AS product_size,
        nullif(trim(product_brand), '')          AS product_brand,
        nullif(trim(product_material), '')       AS product_material,
        nullif(trim(product_description), '')    AS product_description,
        product_rating,
        product_reviews,
        CAST(date_parse(nullif(trim(product_release_date), ''), '%c/%e/%Y') AS DATE) AS product_release_date,
        CAST(date_parse(nullif(trim(product_expiry_date), ''), '%c/%e/%Y') AS DATE)  AS product_expiry_date,
        CAST(date_parse(nullif(trim(sale_date), ''), '%c/%e/%Y') AS DATE)            AS sale_date,
        sale_quantity,
        sale_total_price,
        nullif(trim(store_name), '')             AS store_name,
        nullif(trim(store_location), '')         AS store_location,
        nullif(trim(store_city), '')             AS store_city,
        nullif(trim(store_state), '')            AS store_state,
        nullif(trim(store_country), '')          AS store_country,
        nullif(trim(store_phone), '')            AS store_phone,
        nullif(trim(store_email), '')            AS store_email,
        nullif(trim(supplier_name), '')          AS supplier_name,
        nullif(trim(supplier_contact), '')       AS supplier_contact,
        nullif(trim(supplier_email), '')         AS supplier_email,
        nullif(trim(supplier_phone), '')         AS supplier_phone,
        nullif(trim(supplier_address), '')       AS supplier_address,
        nullif(trim(supplier_city), '')          AS supplier_city,
        nullif(trim(supplier_country), '')       AS supplier_country
    FROM sources
)
SELECT
    row_number() OVER (ORDER BY source_file, source_id) AS sale_key,
    source_system, source_file, source_id,
    customer_first_name, customer_last_name, customer_age, customer_email,
    customer_country, customer_postal_code, customer_pet_type, customer_pet_name,
    customer_pet_breed, seller_first_name, seller_last_name, seller_email,
    seller_country, seller_postal_code,
    lower(to_hex(sha256(to_utf8(concat_ws('|',
        coalesce(product_name, '<null>'),
        coalesce(product_category, '<null>'),
        coalesce(pet_category, '<null>'),
        coalesce(product_brand, '<null>'),
        coalesce(product_color, '<null>'),
        coalesce(product_size, '<null>'),
        coalesce(product_material, '<null>'),
        coalesce(CAST(product_price AS VARCHAR), '<null>'),
        coalesce(CAST(product_quantity AS VARCHAR), '<null>'),
        coalesce(CAST(product_weight AS VARCHAR), '<null>'),
        coalesce(CAST(product_rating AS VARCHAR), '<null>'),
        coalesce(CAST(product_reviews AS VARCHAR), '<null>'),
        coalesce(CAST(product_release_date AS VARCHAR), '<null>'),
        coalesce(CAST(product_expiry_date AS VARCHAR), '<null>'),
        coalesce(product_description, '<null>')
    ))))) AS product_hash,
    product_name, product_category, product_price, product_quantity, pet_category,
    product_weight, product_color, product_size, product_brand, product_material,
    product_description, product_rating, product_reviews, product_release_date,
    product_expiry_date, sale_date, sale_quantity, sale_total_price,
    store_name, store_location, store_city, store_state, store_country, store_phone,
    store_email, supplier_name, supplier_contact, supplier_email, supplier_phone,
    supplier_address, supplier_city, supplier_country
FROM cleaned;
