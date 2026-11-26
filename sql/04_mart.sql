TRUNCATE TABLE cdm.dm_sales_performance;

INSERT INTO cdm.dm_sales_performance (
    report_dt, campaign_id, campaign_name, channel_id, channel_name,
    orders_count, customers_count, order_amount, avg_order_amount,
    new_customers, campaign_budget, spend, revenue, roi
)
WITH purchases AS (
    SELECT order_dt, campaign_id, customer_id, order_amount,
           row_number() OVER (PARTITION BY customer_id ORDER BY order_dt, order_id) AS purchase_no
    FROM dds.fact_orders
    WHERE order_status = 'completed'
), daily AS (
    SELECT order_dt AS report_dt, campaign_id,
           count(*) AS orders_count, count(DISTINCT customer_id) AS customers_count,
           sum(order_amount) AS revenue, round(avg(order_amount), 2) AS avg_order_amount,
           count(CASE WHEN purchase_no = 1 THEN 1 END) AS new_customers
    FROM purchases
    GROUP BY order_dt, campaign_id
), priced AS (
    SELECT d.*, c.campaign_name, c.channel_id, ch.channel_name, c.budget,
           d.orders_count * ch.cpa_rate AS spend
    FROM daily AS d
    JOIN dds.dim_campaigns AS c ON c.campaign_id = d.campaign_id
    JOIN dds.dim_channels AS ch ON ch.channel_id = c.channel_id
)
SELECT report_dt, campaign_id, campaign_name, channel_id, channel_name,
       orders_count, customers_count, revenue, avg_order_amount,
       new_customers, budget, spend, revenue,
       round(100 * (revenue - spend) / nullif(spend, 0), 2)
FROM priced;
