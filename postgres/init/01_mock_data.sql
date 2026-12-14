-- =====================================================================
-- Источник №2: PostgreSQL, public.mock_data - следующие 5 файлов (5 000 строк).
-- Данные кладутся "как есть"; даты остаются строками M/D/YYYY,
-- очистка и приведение типов - задача ETL в Trino.
-- =====================================================================

DROP TABLE IF EXISTS mock_data CASCADE;

CREATE TABLE mock_data (
    source_file          TEXT,
    id                   INTEGER,
    customer_first_name  TEXT,
    customer_last_name   TEXT,
    customer_age         INTEGER,
    customer_email       TEXT,
    customer_country     TEXT,
    customer_postal_code TEXT,
    customer_pet_type    TEXT,
    customer_pet_name    TEXT,
    customer_pet_breed   TEXT,
    seller_first_name    TEXT,
    seller_last_name     TEXT,
    seller_email         TEXT,
    seller_country       TEXT,
    seller_postal_code   TEXT,
    product_name         TEXT,
    product_category     TEXT,
    product_price        NUMERIC(10, 2),
    product_quantity     INTEGER,
    sale_date            TEXT,
    sale_customer_id     INTEGER,
    sale_seller_id       INTEGER,
    sale_product_id      INTEGER,
    sale_quantity        INTEGER,
    sale_total_price     NUMERIC(12, 2),
    store_name           TEXT,
    store_location       TEXT,
    store_city           TEXT,
    store_state          TEXT,
    store_country        TEXT,
    store_phone          TEXT,
    store_email          TEXT,
    pet_category         TEXT,
    product_weight       NUMERIC(8, 2),
    product_color        TEXT,
    product_size         TEXT,
    product_brand        TEXT,
    product_material     TEXT,
    product_description  TEXT,
    product_rating       NUMERIC(3, 1),
    product_reviews      INTEGER,
    product_release_date TEXT,
    product_expiry_date  TEXT,
    supplier_name        TEXT,
    supplier_contact     TEXT,
    supplier_email       TEXT,
    supplier_phone       TEXT,
    supplier_address     TEXT,
    supplier_city        TEXT,
    supplier_country     TEXT
);

-- Загрузка одного файла: COPY в перечисленные колонки CSV + пометка файла-источника
CREATE OR REPLACE PROCEDURE load_mock_file(p_file TEXT)
LANGUAGE plpgsql
AS $$
BEGIN
    EXECUTE format(
        'COPY mock_data (
            id, customer_first_name, customer_last_name, customer_age, customer_email,
            customer_country, customer_postal_code, customer_pet_type, customer_pet_name,
            customer_pet_breed, seller_first_name, seller_last_name, seller_email,
            seller_country, seller_postal_code, product_name, product_category,
            product_price, product_quantity, sale_date, sale_customer_id, sale_seller_id,
            sale_product_id, sale_quantity, sale_total_price, store_name, store_location,
            store_city, store_state, store_country, store_phone, store_email, pet_category,
            product_weight, product_color, product_size, product_brand, product_material,
            product_description, product_rating, product_reviews, product_release_date,
            product_expiry_date, supplier_name, supplier_contact, supplier_email,
            supplier_phone, supplier_address, supplier_city, supplier_country
        ) FROM %L WITH (FORMAT csv, HEADER true, ENCODING ''UTF8'')',
        '/data/' || p_file);

    UPDATE mock_data SET source_file = p_file WHERE source_file IS NULL;
END;
$$;

CALL load_mock_file('MOCK_DATA (5).csv');
CALL load_mock_file('MOCK_DATA (6).csv');
CALL load_mock_file('MOCK_DATA (7).csv');
CALL load_mock_file('MOCK_DATA (8).csv');
CALL load_mock_file('MOCK_DATA (9).csv');

DROP PROCEDURE load_mock_file(TEXT);

ANALYZE mock_data;
