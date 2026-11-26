\set ON_ERROR_STOP on
\pset pager off

SELECT current_database() AS database_name, version() AS engine;
SELECT content AS segment, status FROM gp_segment_configuration
WHERE role = 'p' AND content >= 0 ORDER BY content;

-- Снимок охватывает все 14 колонок. ROLLBACK в конце сохраняет исходную партию.
BEGIN;
CREATE TEMP TABLE mart_before_reload AS
SELECT * FROM cdm.dm_sales_performance
DISTRIBUTED BY (report_dt, campaign_id);

\ir 03_dds.sql
\ir 04_mart.sql
\ir 06_checks.sql

CREATE TEMP TABLE reload_checks (test text, problems bigint) DISTRIBUTED BY (test);
INSERT INTO reload_checks
SELECT 'Строки исходной витрины, потерянные при пересчёте', count(*)
FROM (SELECT * FROM mart_before_reload EXCEPT ALL SELECT * FROM cdm.dm_sales_performance) AS lost;
INSERT INTO reload_checks
SELECT 'Лишние строки после пересчёта', count(*)
FROM (SELECT * FROM cdm.dm_sales_performance EXCEPT ALL SELECT * FROM mart_before_reload) AS added;

INSERT INTO reload_checks
WITH entities (stg_name, dds_name, fields) AS (
    VALUES ('customers', 'dim_customers', 'customer_id customer_name signup_dt region customer_segment'),
           ('channels', 'dim_channels', 'channel_id channel_name channel_type'),
           ('campaigns', 'dim_campaigns', 'campaign_id campaign_name channel_id start_dt end_dt budget'),
           ('orders', 'fact_orders', 'order_id order_dt customer_id campaign_id order_amount order_status'),
           ('order_items', 'fact_order_items', 'order_item_id order_id product_id product_name quantity price')
), required (schema_name, table_name, fields) AS (
    SELECT 'stg', stg_name, fields FROM entities
    UNION ALL SELECT 'dds', dds_name, fields || ' load_dt load_src' FROM entities
    UNION ALL SELECT 'cdm', 'dm_sales_performance',
        'report_dt campaign_id campaign_name channel_id channel_name orders_count customers_count order_amount avg_order_amount new_customers campaign_budget spend revenue roi'
), actual AS (
    SELECT n.nspname::text AS schema_name, c.relname::text AS table_name,
           array_agg(a.attname::text) AS fields
    FROM pg_namespace AS n
    JOIN pg_class AS c ON c.relnamespace = n.oid
    JOIN pg_attribute AS a ON a.attrelid = c.oid
    WHERE n.nspname IN ('stg', 'dds', 'cdm') AND c.relkind IN ('r', 'p')
      AND a.attnum > 0 AND NOT a.attisdropped
    GROUP BY n.nspname, c.relname
)
SELECT 'Обязательные таблицы и их колонки', count(*)
FROM required AS r LEFT JOIN actual AS a USING (schema_name, table_name)
WHERE a.table_name IS NULL OR NOT (string_to_array(r.fields, ' ') <@ a.fields);

INSERT INTO reload_checks
SELECT 'Время и источник загрузки в каждой строке DDS', count(*)
FROM (
    SELECT load_dt, load_src, 'stg.customers' AS expected_src FROM dds.dim_customers
    UNION ALL SELECT load_dt, load_src, 'stg.channels' FROM dds.dim_channels
    UNION ALL SELECT load_dt, load_src, 'stg.campaigns' FROM dds.dim_campaigns
    UNION ALL SELECT load_dt, load_src, 'stg.orders' FROM dds.fact_orders
    UNION ALL SELECT load_dt, load_src, 'stg.order_items' FROM dds.fact_order_items
) AS batch
WHERE load_dt IS NULL OR load_src IS DISTINCT FROM expected_src;

INSERT INTO reload_checks
SELECT 'Разные регионы, сегменты, цены и суммы заказов',
       CASE WHEN (SELECT count(DISTINCT region) FROM stg.customers) >= 2
             AND (SELECT count(DISTINCT customer_segment) FROM stg.customers) >= 2
             AND (SELECT min(price) < max(price) FROM stg.order_items)
             AND (SELECT min(order_amount) < max(order_amount) FROM stg.orders)
            THEN 0 ELSE 1 END;

SELECT test, problems FROM reload_checks ORDER BY test;
DO $check$
BEGIN
    IF EXISTS (SELECT 1 FROM reload_checks WHERE problems <> 0) THEN
        RAISE EXCEPTION 'Расхождения при проверке структуры или пересчёта витрины';
    END IF;
END;
$check$;

SELECT count(*) AS mart_rows, sum(orders_count) AS completed_orders,
       sum(new_customers) AS first_time_buyers, sum(revenue) AS revenue, sum(spend) AS spend
FROM cdm.dm_sales_performance;
SELECT order_status, count(*) AS orders FROM dds.fact_orders
GROUP BY order_status ORDER BY order_status;
ROLLBACK;
