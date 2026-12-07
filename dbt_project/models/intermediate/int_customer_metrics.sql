WITH customer_orders AS (
    SELECT
        c.customer_unique_id,
        c.customer_zip_code_prefix,
        c.customer_city,
        c.customer_state,
        o.order_id,
        o.order_status,
        o.order_purchase_timestamp,
        COALESCE(op.order_payment_total, 0)::NUMERIC(12, 2) AS order_payment_total,
        COALESCE(op.is_bnpl, FALSE) AS is_bnpl,
        ROW_NUMBER() OVER (
            PARTITION BY c.customer_unique_id
            ORDER BY o.order_purchase_timestamp ASC, o.order_id ASC
        ) AS asc_rn,
        ROW_NUMBER() OVER (
            PARTITION BY c.customer_unique_id
            ORDER BY o.order_purchase_timestamp DESC, o.order_id DESC
        ) AS desc_rn
    FROM {{ ref('stg_orders') }} o
    INNER JOIN {{ ref('stg_customers') }} c
        ON o.customer_id = c.customer_id
    LEFT JOIN {{ ref('int_order_payments') }} op
        ON o.order_id = op.order_id
),

aggregated AS (
    SELECT
        customer_unique_id,
        MAX(CASE WHEN desc_rn = 1 THEN customer_zip_code_prefix END)::VARCHAR(5) AS customer_zip_code_prefix,
        MAX(CASE WHEN desc_rn = 1 THEN customer_city END)::VARCHAR(100) AS customer_city,
        MAX(CASE WHEN desc_rn = 1 THEN customer_state END)::VARCHAR(2) AS customer_state,
        MIN(order_purchase_timestamp)::DATE AS first_order_date,
        MAX(order_purchase_timestamp)::DATE AS last_order_date,
        COUNT(*)::INTEGER AS total_orders,
        COUNT(*) FILTER (WHERE order_status = 'delivered')::INTEGER AS delivered_orders,
        SUM(order_payment_total)::NUMERIC(12, 2) AS lifetime_spend,
        COUNT(*) FILTER (WHERE is_bnpl)::INTEGER AS bnpl_orders_count,
        BOOL_OR(CASE WHEN asc_rn = 1 THEN is_bnpl ELSE FALSE END) AS first_order_used_bnpl
    FROM customer_orders
    GROUP BY customer_unique_id
),

rfm_scored AS (
    SELECT
        *,
        DATE_TRUNC('month', first_order_date)::DATE AS cohort_month,
        (delivered_orders >= 2) AS is_repeat_customer,
        (bnpl_orders_count >= 1) AS ever_used_bnpl,
        ('2018-10-17'::DATE - last_order_date)::INTEGER AS recency_days,
        NTILE(5) OVER (ORDER BY ('2018-10-17'::DATE - last_order_date) DESC)::INTEGER AS r_score,
        CASE
            WHEN total_orders >= 4 THEN 5
            WHEN total_orders = 3 THEN 4
            WHEN total_orders = 2 THEN 3
            ELSE 1
        END::INTEGER AS f_score,
        NTILE(5) OVER (ORDER BY lifetime_spend ASC)::INTEGER AS m_score
    FROM aggregated
)

SELECT
    customer_unique_id,
    customer_zip_code_prefix,
    customer_city,
    customer_state,
    first_order_date,
    last_order_date,
    cohort_month,
    total_orders,
    delivered_orders,
    is_repeat_customer,
    lifetime_spend,
    bnpl_orders_count,
    ever_used_bnpl,
    first_order_used_bnpl,
    recency_days,
    r_score,
    f_score,
    m_score,
    CASE
        WHEN r_score >= 4 AND f_score >= 3 AND m_score >= 4 THEN 'Champions'
        WHEN f_score >= 3 AND r_score >= 3 THEN 'Loyal Customers'
        WHEN r_score >= 4 AND m_score >= 4 THEN 'Potential Loyalists'
        WHEN r_score >= 4 THEN 'New Customers'
        WHEN r_score = 2 OR (r_score = 3 AND m_score >= 3) THEN 'At Risk'
        ELSE 'Hibernating'
    END::VARCHAR(30) AS rfm_segment
FROM rfm_scored
