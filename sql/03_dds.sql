-- Полное обновление снимка. Для отдельного запуска используйте транзакцию из README.
TRUNCATE TABLE dds.fact_order_items, dds.fact_orders,
               dds.dim_campaigns, dds.dim_channels, dds.dim_customers;

INSERT INTO dds.dim_customers (customer_id, customer_name, signup_dt, region, customer_segment, load_src)
SELECT DISTINCT customer_id, customer_name, signup_dt, region, customer_segment, 'stg.customers'
FROM stg.customers;

INSERT INTO dds.dim_channels (channel_id, channel_name, channel_type, cpa_rate, load_src)
SELECT DISTINCT channel_id, channel_name, channel_type, cpa_rate, 'stg.channels'
FROM stg.channels;

INSERT INTO dds.dim_campaigns (campaign_id, campaign_name, channel_id, start_dt, end_dt, budget, load_src)
SELECT DISTINCT campaign_id, campaign_name, channel_id, start_dt, end_dt, budget, 'stg.campaigns'
FROM stg.campaigns;

INSERT INTO dds.fact_orders (order_id, order_dt, customer_id, campaign_id, order_amount, order_status, load_src)
SELECT order_id, order_dt, customer_id, campaign_id, order_amount, order_status, 'stg.orders'
FROM stg.orders;

INSERT INTO dds.fact_order_items (order_item_id, order_id, product_id, product_name, quantity, price, load_src)
SELECT order_item_id, order_id, product_id, product_name, quantity, price, 'stg.order_items'
FROM stg.order_items;
