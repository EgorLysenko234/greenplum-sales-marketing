-- 40 клиентов в каждой месячной когорте. Регистрация предшествует первой покупке.
INSERT INTO stg.customers (customer_id, customer_name, signup_dt, region, customer_segment)
SELECT i, 'Клиент ' || i,
       (CASE (i - 1) / 40 WHEN 0 THEN DATE '2025-12-31'
                          WHEN 1 THEN DATE '2026-01-31'
                          ELSE DATE '2026-02-28' END) - ((i - 1) % 7),
       (ARRAY['Урал', 'Сибирь', 'Юг', 'Центр', 'Северо-Запад'])[1 + (i - 1) % 5],
       (ARRAY['Частный', 'Малый бизнес', 'Корпоративный'])[1 + (i - 1) % 3]
FROM generate_series(1, 120) AS g(i);

-- cpa_rate — учебный тариф в рублях за один подтверждённый заказ.
INSERT INTO stg.channels (channel_id, channel_name, channel_type, cpa_rate)
VALUES (1, 'Поиск', 'Контекст', 520.00),
       (2, 'Социальные сети', 'Таргетинг', 380.00),
       (3, 'Партнёры', 'Партнёрская сеть', 650.00),
       (4, 'Рассылки', 'CRM', 180.00);

INSERT INTO stg.campaigns (campaign_id, campaign_name, channel_id, start_dt, end_dt, budget)
SELECT 4 * m + c.channel_id,
       c.channel_name || ' / ' || to_char(DATE '2026-01-01' + m * INTERVAL '1 month', 'YYYY-MM'),
       c.channel_id,
       (DATE '2026-01-01' + m * INTERVAL '1 month')::date,
       (DATE '2026-01-01' + (m + 1) * INTERVAL '1 month')::date - 1,
       14000 + 9000 * (c.channel_id % 3) + 2500 * m
FROM stg.channels AS c CROSS JOIN generate_series(0, 2) AS months(m);

-- Каждому из 900 заказов принадлежат четыре позиции. Цену генерируем один раз.
INSERT INTO stg.order_items (order_item_id, order_id, product_id, product_name, quantity, price)
SELECT i, 1 + (i - 1) / 4, 1 + (i * 13) % 75, 'Товар ' || (1 + (i * 13) % 75),
       1 + i % 3, round((80 + 770 * random())::numeric, 2)
FROM generate_series(1, 3600) AS g(i);

-- В каждом из 90 дней по 10 заказов. Итог заказа собираем из сохранённых цен.
INSERT INTO stg.orders (order_id, order_dt, customer_id, campaign_id, order_amount, order_status)
WITH totals AS (
    SELECT order_id, sum(quantity * price) AS amount,
           (order_id - 1) / 10 AS day_no, (order_id - 1) % 10 AS slot
    FROM stg.order_items
    GROUP BY order_id
), dated AS (
    SELECT totals.*, DATE '2026-01-01' + day_no AS order_dt,
           CASE slot WHEN 4 THEN 0 WHEN 8 THEN 1 ELSE slot END AS customer_slot
    FROM totals
), numbered AS (
    SELECT dated.*, extract(month FROM order_dt)::integer AS month_no
    FROM dated
)
SELECT order_id, order_dt,
       1 + (day_no * 17 + customer_slot * 3) % (40 * month_no),
       4 * (month_no - 1) + 1 + (day_no + slot) % 4,
       amount,
       CASE (day_no + slot) % 10 WHEN 0 THEN 'cancelled'
                                 WHEN 1 THEN 'returned'
                                 ELSE 'completed' END
FROM numbered;
