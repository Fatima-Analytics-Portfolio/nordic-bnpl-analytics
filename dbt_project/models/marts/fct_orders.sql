{{
    config(
        post_hook=[
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_order_id ON {{ this }} (order_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_customer_unique_id ON {{ this }} (customer_unique_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_product_id ON {{ this }} (product_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_seller_id ON {{ this }} (seller_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_purchase_date_key ON {{ this }} (purchase_date_key)",
            "CREATE INDEX IF NOT EXISTS idx_fct_orders_order_status ON {{ this }} (order_status)"
        ]
    )
}}

SELECT
    MD5(oi.order_id || '-' || oi.order_item_id)::VARCHAR(32) AS order_item_sk,
    oi.order_id,
    oi.order_item_id,
    c.customer_unique_id,
    oi.product_id,
    oi.seller_id,
    DATE_TRUNC('day', o.order_purchase_timestamp)::DATE AS purchase_date_key,
    o.order_status,
    o.order_purchase_timestamp,
    o.order_approved_at,
    o.order_delivered_carrier_date,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,
    oi.shipping_limit_date,
    oi.price AS item_price,
    oi.freight_value,
    oi.item_total_value,
    COALESCE(op.is_bnpl, FALSE) AS is_bnpl,
    op.primary_payment_type,
    op.max_installments,
    op.order_payment_total,
    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
            THEN (o.order_delivered_customer_date::DATE - o.order_estimated_delivery_date::DATE)::NUMERIC(8, 2)
    END AS sla_variance_days,
    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
            THEN (o.order_delivered_customer_date > o.order_estimated_delivery_date)
    END AS is_late_delivery,
    CASE
        WHEN o.order_delivered_carrier_date IS NOT NULL
         AND o.order_approved_at IS NOT NULL
         AND o.order_delivered_carrier_date >= o.order_approved_at
            THEN ROUND((EXTRACT(EPOCH FROM (o.order_delivered_carrier_date - o.order_approved_at)) / 86400.0)::NUMERIC, 2)::NUMERIC(8, 2)
    END AS seller_handoff_days,
    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
         AND o.order_delivered_carrier_date IS NOT NULL
         AND o.order_delivered_customer_date >= o.order_delivered_carrier_date
            THEN ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_delivered_carrier_date)) / 86400.0)::NUMERIC, 2)::NUMERIC(8, 2)
    END AS transit_days,
    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
            THEN ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400.0)::NUMERIC, 2)::NUMERIC(8, 2)
    END AS total_delivery_days,
    CASE
        WHEN o.order_delivered_carrier_date IS NOT NULL
            THEN (o.order_delivered_carrier_date > oi.shipping_limit_date)
    END AS is_late_seller_dispatch,
    r.avg_review_score AS review_score,
    CASE
        WHEN r.avg_review_score IS NOT NULL
            THEN (r.avg_review_score = 1.00)
    END AS is_one_star_review,
    o.has_chronological_anomaly
FROM {{ ref('stg_order_items') }} oi
INNER JOIN {{ ref('stg_orders') }} o
    ON oi.order_id = o.order_id
INNER JOIN {{ ref('stg_customers') }} c
    ON o.customer_id = c.customer_id
LEFT JOIN {{ ref('int_order_payments') }} op
    ON o.order_id = op.order_id
LEFT JOIN {{ ref('int_order_reviews') }} r
    ON o.order_id = r.order_id
