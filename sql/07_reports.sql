\echo 1. Топ-5 кампаний по ROI за весь период
SELECT campaign_id, campaign_name, sum(revenue) AS revenue, sum(spend) AS spend,
       round(100 * (sum(revenue) - sum(spend)) / nullif(sum(spend), 0), 2) AS roi_pct
FROM cdm.dm_sales_performance
GROUP BY campaign_id, campaign_name
ORDER BY roi_pct DESC NULLS LAST, campaign_id
LIMIT 5;

\echo 2. Расходы и полный бюджет кампании
-- Справочник сохраняет в отчёте также кампании с нулевыми продажами.
WITH spent AS (
    SELECT campaign_id, sum(spend) AS actual_spend
    FROM cdm.dm_sales_performance GROUP BY campaign_id
)
SELECT c.campaign_id, c.campaign_name, c.budget AS campaign_budget,
       coalesce(s.actual_spend, 0) AS actual_spend,
       coalesce(s.actual_spend, 0) - c.budget AS overspend,
       round(100 * coalesce(s.actual_spend, 0) / nullif(c.budget, 0), 2) AS budget_used_pct
FROM dds.dim_campaigns AS c LEFT JOIN spent AS s USING (campaign_id)
ORDER BY overspend DESC, c.campaign_id;

\echo 3. Новые клиенты и доля первых покупок в заказах кампании
SELECT campaign_id, campaign_name, sum(new_customers) AS new_customers,
       sum(orders_count) AS completed_orders,
       round(100.0 * sum(new_customers) / nullif(sum(orders_count), 0), 2) AS first_order_pct
FROM cdm.dm_sales_performance
GROUP BY campaign_id, campaign_name
ORDER BY new_customers DESC, campaign_id;

\echo 4. Показатели рекламных каналов
SELECT channel_id, channel_name, sum(orders_count) AS completed_orders,
       sum(new_customers) AS new_customers, sum(revenue) AS revenue, sum(spend) AS spend,
       round(sum(revenue) / nullif(sum(orders_count), 0), 2) AS avg_order_amount,
       round(100 * (sum(revenue) - sum(spend)) / nullif(sum(spend), 0), 2) AS roi_pct
FROM cdm.dm_sales_performance
GROUP BY channel_id, channel_name
ORDER BY revenue DESC, channel_id;
