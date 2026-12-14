#!/bin/bash
# =====================================================================
# Источник №1: ClickHouse, petshop.mock_data - первые 5 файлов (5 000 строк).
# Данные кладутся "как есть"; даты остаются строками M/D/YYYY,
# очистка и приведение типов - задача ETL в Trino.
# =====================================================================
set -e

ch() { clickhouse-client -u "$CLICKHOUSE_USER" --password "$CLICKHOUSE_PASSWORD" "$@"; }

ch --multiquery <<'SQL'
CREATE DATABASE IF NOT EXISTS petshop;
DROP TABLE IF EXISTS petshop.mock_data;
CREATE TABLE petshop.mock_data
(
    id                   Int32,
    customer_first_name  String,
    customer_last_name   String,
    customer_age         Int32,
    customer_email       String,
    customer_country     String,
    customer_postal_code String,
    customer_pet_type    String,
    customer_pet_name    String,
    customer_pet_breed   String,
    seller_first_name    String,
    seller_last_name     String,
    seller_email         String,
    seller_country       String,
    seller_postal_code   String,
    product_name         String,
    product_category     String,
    product_price        Decimal(10, 2),
    product_quantity     Int32,
    sale_date            String,
    sale_customer_id     Int32,
    sale_seller_id       Int32,
    sale_product_id      Int32,
    sale_quantity        Int32,
    sale_total_price     Decimal(12, 2),
    store_name           String,
    store_location       String,
    store_city           String,
    store_state          String,
    store_country        String,
    store_phone          String,
    store_email          String,
    pet_category         String,
    product_weight       Decimal(8, 2),
    product_color        String,
    product_size         String,
    product_brand        String,
    product_material     String,
    product_description  String,
    product_rating       Decimal(3, 1),
    product_reviews      Int32,
    product_release_date String,
    product_expiry_date  String,
    supplier_name        String,
    supplier_contact     String,
    supplier_email       String,
    supplier_phone       String,
    supplier_address     String,
    supplier_city        String,
    supplier_country     String,
    source_file          String
)
ENGINE = MergeTree
ORDER BY (source_file, id);
SQL

# структура CSV = все колонки таблицы, кроме source_file (его добавляем при вставке)
structure=$(ch -q "SELECT arrayStringConcat(groupArray(name || ' ' || type), ', ')
                   FROM (SELECT name, type FROM system.columns
                         WHERE database = 'petshop' AND table = 'mock_data' AND name != 'source_file'
                         ORDER BY position)")

for f in "MOCK_DATA.csv" "MOCK_DATA (1).csv" "MOCK_DATA (2).csv" "MOCK_DATA (3).csv" "MOCK_DATA (4).csv"; do
    ch -q "INSERT INTO petshop.mock_data SELECT *, '$f' FROM input('$structure') FORMAT CSVWithNames" < "/data/$f"
done
echo "petshop.mock_data: $(ch -q 'SELECT count() FROM petshop.mock_data') rows"
