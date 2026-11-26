CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dds;
CREATE SCHEMA IF NOT EXISTS cdm;

CREATE TABLE stg.customers (
    customer_id integer NOT NULL,
    customer_name text NOT NULL,
    signup_dt date NOT NULL,
    region text NOT NULL,
    customer_segment text NOT NULL
) DISTRIBUTED BY (customer_id);

CREATE TABLE stg.channels (
    channel_id integer NOT NULL,
    channel_name text NOT NULL,
    channel_type text NOT NULL,
    cpa_rate numeric(10,2) NOT NULL CHECK (cpa_rate >= 0)
) DISTRIBUTED BY (channel_id);

CREATE TABLE stg.campaigns (
    campaign_id integer NOT NULL,
    campaign_name text NOT NULL,
    channel_id integer NOT NULL,
    start_dt date NOT NULL,
    end_dt date NOT NULL,
    budget numeric(14,2) NOT NULL CHECK (budget >= 0)
) DISTRIBUTED BY (campaign_id);

CREATE TABLE stg.orders (
    order_id integer NOT NULL,
    order_dt date NOT NULL,
    customer_id integer NOT NULL,
    campaign_id integer NOT NULL,
    order_amount numeric(14,2) NOT NULL,
    order_status text NOT NULL
) DISTRIBUTED BY (order_id);

CREATE TABLE stg.order_items (
    order_item_id integer NOT NULL,
    order_id integer NOT NULL,
    product_id integer NOT NULL,
    product_name text NOT NULL,
    quantity integer NOT NULL CHECK (quantity > 0),
    price numeric(12,2) NOT NULL CHECK (price > 0)
) DISTRIBUTED BY (order_id);

CREATE TABLE dds.dim_customers (
    customer_id integer PRIMARY KEY,
    customer_name text NOT NULL,
    signup_dt date NOT NULL,
    region text NOT NULL,
    customer_segment text NOT NULL,
    load_dt timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    load_src text NOT NULL
) DISTRIBUTED BY (customer_id);

CREATE TABLE dds.dim_channels (
    channel_id integer PRIMARY KEY,
    channel_name text NOT NULL,
    channel_type text NOT NULL,
    cpa_rate numeric(10,2) NOT NULL,
    load_dt timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    load_src text NOT NULL
) DISTRIBUTED REPLICATED;

CREATE TABLE dds.dim_campaigns (
    campaign_id integer PRIMARY KEY,
    campaign_name text NOT NULL,
    channel_id integer NOT NULL,
    start_dt date NOT NULL,
    end_dt date NOT NULL,
    budget numeric(14,2) NOT NULL,
    load_dt timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    load_src text NOT NULL
) DISTRIBUTED REPLICATED;

CREATE TABLE dds.fact_orders (
    order_id integer NOT NULL,
    order_dt date NOT NULL,
    customer_id integer NOT NULL,
    campaign_id integer NOT NULL,
    order_amount numeric(14,2) NOT NULL,
    order_status text NOT NULL,
    load_dt timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    load_src text NOT NULL
) DISTRIBUTED BY (order_id)
PARTITION BY RANGE (order_dt);

CREATE TABLE dds.fact_orders_202601 PARTITION OF dds.fact_orders
    FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');
CREATE TABLE dds.fact_orders_202602 PARTITION OF dds.fact_orders
    FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');
CREATE TABLE dds.fact_orders_202603 PARTITION OF dds.fact_orders
    FOR VALUES FROM ('2026-03-01') TO ('2026-04-01');

CREATE TABLE dds.fact_order_items (
    order_item_id integer NOT NULL,
    order_id integer NOT NULL,
    product_id integer NOT NULL,
    product_name text NOT NULL,
    quantity integer NOT NULL,
    price numeric(12,2) NOT NULL,
    load_dt timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    load_src text NOT NULL
) DISTRIBUTED BY (order_id);

CREATE TABLE cdm.dm_sales_performance (
    report_dt date NOT NULL,
    campaign_id integer NOT NULL,
    campaign_name text NOT NULL,
    channel_id integer NOT NULL,
    channel_name text NOT NULL,
    orders_count bigint NOT NULL,
    customers_count bigint NOT NULL,
    order_amount numeric(18,2) NOT NULL,
    avg_order_amount numeric(14,2) NOT NULL,
    new_customers bigint NOT NULL,
    campaign_budget numeric(14,2) NOT NULL,
    spend numeric(18,2) NOT NULL,
    revenue numeric(18,2) NOT NULL,
    roi numeric(18,2)
) DISTRIBUTED BY (report_dt, campaign_id);
