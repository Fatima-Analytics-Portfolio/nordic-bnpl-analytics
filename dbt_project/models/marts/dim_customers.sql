{{
    config(
        post_hook=[
            "CREATE INDEX IF NOT EXISTS idx_dim_customers_rfm_segment ON {{ this }} (rfm_segment)",
            "CREATE INDEX IF NOT EXISTS idx_dim_customers_cohort_month ON {{ this }} (cohort_month)",
            "CREATE INDEX IF NOT EXISTS idx_dim_customers_state ON {{ this }} (customer_state)"
        ]
    )
}}

SELECT
    cm.customer_unique_id,
    cm.customer_zip_code_prefix,
    cm.customer_city,
    cm.customer_state,
    {{ brazil_region('cm.customer_state') }} AS customer_region,
    g.lat AS customer_lat,
    g.lng AS customer_lng,
    cm.first_order_date,
    cm.last_order_date,
    cm.cohort_month,
    cm.total_orders,
    cm.delivered_orders,
    cm.is_repeat_customer,
    cm.lifetime_spend,
    cm.bnpl_orders_count,
    cm.ever_used_bnpl,
    cm.first_order_used_bnpl,
    cm.recency_days,
    cm.r_score,
    cm.f_score,
    cm.m_score,
    cm.rfm_segment
FROM {{ ref('int_customer_metrics') }} cm
LEFT JOIN {{ ref('stg_geolocation') }} g
    ON cm.customer_zip_code_prefix = g.zip_code_prefix
