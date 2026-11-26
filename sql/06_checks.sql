\set ON_ERROR_STOP on
-- Временные объекты существуют только в текущем сеансе psql.
CREATE TEMP VIEW qa_layer_counts AS
SELECT 'customers' AS entity, 100 AS minimum,
       (SELECT count(*) FROM stg.customers) AS stg_rows,
       (SELECT count(*) FROM dds.dim_customers) AS dds_rows
UNION ALL SELECT 'channels', 4, (SELECT count(*) FROM stg.channels), (SELECT count(*) FROM dds.dim_channels)
UNION ALL SELECT 'campaigns', 10, (SELECT count(*) FROM stg.campaigns), (SELECT count(*) FROM dds.dim_campaigns)
UNION ALL SELECT 'orders', 600, (SELECT count(*) FROM stg.orders), (SELECT count(*) FROM dds.fact_orders)
UNION ALL SELECT 'order_items', 2000, (SELECT count(*) FROM stg.order_items), (SELECT count(*) FROM dds.fact_order_items);

SELECT * FROM qa_layer_counts ORDER BY entity;

CREATE TEMP TABLE qa_sales_checks (test text, problems bigint) DISTRIBUTED BY (test);

INSERT INTO qa_sales_checks
SELECT 'Минимум STG и перенос строк в DDS', count(*)
FROM qa_layer_counts WHERE stg_rows < minimum OR stg_rows <> dds_rows;

INSERT INTO qa_sales_checks
SELECT 'Дубли идентификаторов в фактах',
       (SELECT count(*) - count(DISTINCT order_id) FROM dds.fact_orders)
     + (SELECT count(*) - count(DISTINCT order_item_id) FROM dds.fact_order_items);

INSERT INTO qa_sales_checks
SELECT 'Сохранность заказов и их ключей при переносе из STG', count(*)
FROM stg.orders AS s FULL JOIN dds.fact_orders AS f USING (order_id)
WHERE s.order_id IS NULL OR f.order_id IS NULL OR s.customer_id IS DISTINCT FROM f.customer_id
   OR s.campaign_id IS DISTINCT FROM f.campaign_id OR s.order_dt IS DISTINCT FROM f.order_dt
   OR s.order_status IS DISTINCT FROM f.order_status OR s.order_amount IS DISTINCT FROM f.order_amount;

INSERT INTO qa_sales_checks
SELECT 'Три допустимых статуса', CASE WHEN count(DISTINCT order_status) = 3
       AND count(CASE WHEN order_status NOT IN ('completed', 'cancelled', 'returned') THEN 1 END) = 0
       THEN 0 ELSE 1 END
FROM dds.fact_orders;

INSERT INTO qa_sales_checks
SELECT 'Связи заказа и даты регистрации и кампании', count(*)
FROM dds.fact_orders AS o
LEFT JOIN dds.dim_customers AS u USING (customer_id)
LEFT JOIN dds.dim_campaigns AS c USING (campaign_id)
LEFT JOIN dds.dim_channels AS ch ON ch.channel_id = c.channel_id
WHERE u.customer_id IS NULL OR c.campaign_id IS NULL OR ch.channel_id IS NULL
   OR o.order_dt < u.signup_dt OR o.order_dt NOT BETWEEN c.start_dt AND c.end_dt;

INSERT INTO qa_sales_checks
SELECT 'Связи позиций и сумма заказа', count(*)
FROM dds.fact_orders AS o
FULL JOIN (
    SELECT order_id, sum(quantity * price) AS amount
    FROM dds.fact_order_items GROUP BY order_id
) AS i ON i.order_id = o.order_id
WHERE o.order_id IS NULL OR i.order_id IS NULL OR o.order_amount IS DISTINCT FROM i.amount;

INSERT INTO qa_sales_checks
SELECT 'Витрина заполнена', CASE WHEN count(*) > 0 THEN 0 ELSE 1 END
FROM cdm.dm_sales_performance;

INSERT INTO qa_sales_checks
SELECT 'Дубли дня и кампании', count(*)
FROM (SELECT report_dt, campaign_id FROM cdm.dm_sales_performance
      GROUP BY report_dt, campaign_id HAVING count(*) > 1) AS duplicates;

-- FULL JOIN выявляет также пропавшую или лишнюю группу витрины.
INSERT INTO qa_sales_checks
SELECT 'Завершённые заказы по каждому дню и кампании', count(*)
FROM (
    SELECT order_dt, campaign_id, count(*) AS orders, count(DISTINCT customer_id) AS customers,
           sum(order_amount) AS amount, round(avg(order_amount), 2) AS avg_amount
    FROM dds.fact_orders WHERE order_status = 'completed'
    GROUP BY order_dt, campaign_id
) AS f
FULL JOIN cdm.dm_sales_performance AS m
  ON m.report_dt = f.order_dt AND m.campaign_id = f.campaign_id
WHERE f.order_dt IS NULL OR m.report_dt IS NULL OR m.orders_count IS DISTINCT FROM f.orders
   OR m.customers_count IS DISTINCT FROM f.customers OR m.order_amount IS DISTINCT FROM f.amount
   OR m.avg_order_amount IS DISTINCT FROM f.avg_amount;

-- Независимое определение первой покупки через DISTINCT ON.
INSERT INTO qa_sales_checks
SELECT 'Атрибуция новых клиентов', count(*)
FROM (
    SELECT order_dt, campaign_id, count(*) AS new_count
    FROM (
        SELECT DISTINCT ON (customer_id) customer_id, order_dt, campaign_id
        FROM dds.fact_orders WHERE order_status = 'completed'
        ORDER BY customer_id, order_dt, order_id
    ) AS first_orders
    GROUP BY order_dt, campaign_id
) AS f
FULL JOIN cdm.dm_sales_performance AS m
  ON m.report_dt = f.order_dt AND m.campaign_id = f.campaign_id
WHERE m.report_dt IS NULL OR m.new_customers IS DISTINCT FROM coalesce(f.new_count, 0);

INSERT INTO qa_sales_checks
SELECT 'Атрибуты кампании, бюджет, затраты, выручка и ROI', count(*)
FROM cdm.dm_sales_performance AS m
LEFT JOIN dds.dim_campaigns AS c ON c.campaign_id = m.campaign_id
LEFT JOIN dds.dim_channels AS ch ON ch.channel_id = c.channel_id
WHERE m.campaign_name IS DISTINCT FROM c.campaign_name
   OR m.channel_id IS DISTINCT FROM c.channel_id OR m.channel_name IS DISTINCT FROM ch.channel_name
   OR m.campaign_budget IS DISTINCT FROM c.budget OR m.revenue IS DISTINCT FROM m.order_amount
   OR m.spend IS DISTINCT FROM m.orders_count * ch.cpa_rate
   OR m.roi IS DISTINCT FROM round(100 * (m.revenue - m.spend) / nullif(m.spend, 0), 2)
   OR m.orders_count <= 0 OR m.customers_count NOT BETWEEN 1 AND m.orders_count
   OR m.new_customers NOT BETWEEN 0 AND m.customers_count;

SELECT test, problems FROM qa_sales_checks ORDER BY test;
DO $check$
BEGIN
    IF EXISTS (SELECT 1 FROM qa_sales_checks WHERE problems <> 0) THEN
        RAISE EXCEPTION 'Проверки данных выявили расхождения. См. столбец problems выше.';
    END IF;
END;
$check$;

DROP TABLE pg_temp.qa_sales_checks;
DROP VIEW pg_temp.qa_layer_counts;
