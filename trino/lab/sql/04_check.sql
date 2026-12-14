-- =====================================================================
-- 04. Сверка: источники (оба каталога) <-> staging <-> звезда <-> витрины.
-- Количество продаж, штук и выручка должны совпасть на всех слоях.
-- =====================================================================

SELECT * FROM (
    SELECT 1 AS step, 'source: clickhouse.petshop.mock_data' AS layer, count(*) AS sales,
           sum(sale_quantity) AS quantity, sum(sale_total_price) AS revenue
    FROM clickhouse.petshop.mock_data
    UNION ALL
    SELECT 2, 'source: postgresql.public.mock_data', count(*), sum(sale_quantity), sum(sale_total_price)
    FROM postgresql.public.mock_data
    UNION ALL
    SELECT 3, 'staging.mock_data', count(*), sum(sale_quantity), sum(sale_total_price)
    FROM clickhouse.staging.mock_data
    UNION ALL
    SELECT 4, 'star.fact_sales', count(*), sum(quantity), sum(total_price)
    FROM clickhouse.star.fact_sales
    UNION ALL
    SELECT 5, 'reports.report_product_sales', sum(orders_count), sum(total_quantity), sum(total_revenue)
    FROM clickhouse.reports.report_product_sales
    UNION ALL
    SELECT 6, 'reports.report_customer_sales', sum(orders_count), sum(total_quantity), sum(total_spent)
    FROM clickhouse.reports.report_customer_sales
    UNION ALL
    SELECT 7, 'reports.report_time_sales', sum(orders_count), sum(total_quantity), sum(revenue)
    FROM clickhouse.reports.report_time_sales
    UNION ALL
    SELECT 8, 'reports.report_store_sales', sum(orders_count), sum(total_quantity), sum(revenue)
    FROM clickhouse.reports.report_store_sales
    UNION ALL
    SELECT 9, 'reports.report_supplier_sales', sum(orders_count), sum(total_quantity), sum(revenue)
    FROM clickhouse.reports.report_supplier_sales
    UNION ALL
    SELECT 10, 'reports.report_product_quality', sum(orders_count), sum(total_quantity), sum(revenue)
    FROM clickhouse.reports.report_product_quality
)
ORDER BY step;

-- Факты без соответствующих измерений (ожидается 0 во всех колонках)
SELECT count_if(d.date_key IS NULL)       AS no_date,
       count_if(c.customer_key IS NULL)   AS no_customer,
       count_if(s.seller_key IS NULL)     AS no_seller,
       count_if(p.product_key IS NULL)    AS no_product,
       count_if(st.store_key IS NULL)     AS no_store,
       count_if(sup.supplier_key IS NULL) AS no_supplier
FROM clickhouse.star.fact_sales f
LEFT JOIN clickhouse.star.dim_date d       ON d.date_key = f.date_key
LEFT JOIN clickhouse.star.dim_customer c   ON c.customer_key = f.customer_key
LEFT JOIN clickhouse.star.dim_seller s     ON s.seller_key = f.seller_key
LEFT JOIN clickhouse.star.dim_product p    ON p.product_key = f.product_key
LEFT JOIN clickhouse.star.dim_store st     ON st.store_key = f.store_key
LEFT JOIN clickhouse.star.dim_supplier sup ON sup.supplier_key = f.supplier_key;
