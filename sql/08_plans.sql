\set ON_ERROR_STOP on
-- Две пары запросов с одинаковым бизнес-результатом внутри каждой пары.
CREATE TEMP VIEW feb_dds AS
SELECT campaign_id, sum(order_amount) AS revenue
FROM dds.fact_orders
WHERE order_dt >= DATE '2026-02-01' AND order_dt < DATE '2026-03-01'
  AND order_status = 'completed'
GROUP BY campaign_id;

CREATE TEMP VIEW feb_cdm AS
SELECT campaign_id, sum(revenue) AS revenue
FROM cdm.dm_sales_performance
WHERE report_dt >= DATE '2026-02-01' AND report_dt < DATE '2026-03-01'
GROUP BY campaign_id;

-- Те же позиции и колонки для контрольного соединения с другим распределением.
CREATE TEMP TABLE items_by_item AS
SELECT order_item_id, order_id, product_id, product_name, quantity, price, load_dt, load_src
FROM dds.fact_order_items
DISTRIBUTED BY (order_item_id);
ANALYZE items_by_item;

CREATE TEMP VIEW feb_join_by_item AS
SELECT sum(i.quantity * i.price) AS revenue
FROM dds.fact_orders AS o JOIN items_by_item AS i USING (order_id)
WHERE o.order_dt >= DATE '2026-02-01' AND o.order_dt < DATE '2026-03-01'
  AND o.order_status = 'completed';

CREATE TEMP VIEW feb_join_by_order AS
SELECT sum(i.quantity * i.price) AS revenue
FROM dds.fact_orders AS o JOIN dds.fact_order_items AS i USING (order_id)
WHERE o.order_dt >= DATE '2026-02-01' AND o.order_dt < DATE '2026-03-01'
  AND o.order_status = 'completed';

\echo [check]
SELECT count(*) AS unequal_campaigns
FROM feb_dds AS f FULL JOIN feb_cdm AS m USING (campaign_id)
WHERE f.revenue IS DISTINCT FROM m.revenue;
SELECT count(*) AS unequal_joins
FROM feb_join_by_item AS a CROSS JOIN feb_join_by_order AS b
WHERE a.revenue IS DISTINCT FROM b.revenue;

\echo [quarter]
SELECT sum(new_customers) AS first_time_buyers, sum(revenue) AS revenue, sum(spend) AS spend,
       round(100 * (sum(revenue) - sum(spend)) / nullif(sum(spend), 0), 2) AS roi_pct
FROM cdm.dm_sales_performance;

\echo [rows]
SELECT (SELECT count(*) FROM dds.fact_orders
        WHERE order_dt >= DATE '2026-02-01' AND order_dt < DATE '2026-03-01') AS month_orders,
       (SELECT count(*) FROM dds.fact_orders
        WHERE order_dt >= DATE '2026-02-01' AND order_dt < DATE '2026-03-01'
          AND order_status = 'completed') AS completed_orders,
       (SELECT count(*) FROM cdm.dm_sales_performance
        WHERE report_dt >= DATE '2026-02-01' AND report_dt < DATE '2026-03-01') AS mart_rows;

\echo [distribution]
SELECT gp_segment_id, count(*) AS fact_rows FROM dds.fact_orders
GROUP BY gp_segment_id ORDER BY gp_segment_id;

\echo [dds_estimate]
EXPLAIN SELECT * FROM feb_dds;
\echo [dds_actual]
EXPLAIN ANALYZE SELECT * FROM feb_dds;
\echo [cdm_estimate]
EXPLAIN SELECT * FROM feb_cdm;
\echo [cdm_actual]
EXPLAIN ANALYZE SELECT * FROM feb_cdm;
\echo [join_by_item]
EXPLAIN ANALYZE SELECT * FROM feb_join_by_item;
\echo [join_by_order]
EXPLAIN ANALYZE SELECT * FROM feb_join_by_order;
