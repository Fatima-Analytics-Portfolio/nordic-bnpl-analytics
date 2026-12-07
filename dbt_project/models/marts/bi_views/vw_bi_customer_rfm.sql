{{ config(materialized='view') }}

SELECT
    -- Grain & Identity (1 row per persistent customer_unique_id)
    c.customer_unique_id,
    c.customer_zip_code_prefix,
    c.customer_city,
    c.customer_state,
    c.customer_region,
    c.customer_lat,
    c.customer_lng,
    CASE
        WHEN c.customer_lat IS NOT NULL AND c.customer_lng IS NOT NULL
            THEN CONCAT(c.customer_lat::TEXT, ',', c.customer_lng::TEXT)
        ELSE NULL
    END::VARCHAR(64) AS customer_lat_lng,

    -- Acquisition & Cohort Attributes
    c.first_order_date,
    c.last_order_date,
    c.cohort_month,
    TO_CHAR(c.cohort_month, 'YYYY-MM')::VARCHAR(7) AS cohort_year_month,
    (c.cohort_month BETWEEN '2017-01-01'::DATE AND '2018-08-31'::DATE) AS is_full_dataset_cohort,

    -- Order Frequency & Repeat Buyer Dimensions
    c.total_orders,
    c.delivered_orders,
    c.is_repeat_customer,
    CASE
        WHEN c.is_repeat_customer THEN 'Repeat Buyer (2+)'
        ELSE 'One-Time Buyer (1)'
    END::VARCHAR(25) AS buyer_type,
    CASE
        WHEN c.is_repeat_customer THEN c.customer_unique_id
        ELSE NULL
    END::VARCHAR(32) AS repeat_customer_id,

    -- Monetary & BNPL Adoption Metrics (BRL)
    c.lifetime_spend,
    CASE
        WHEN c.is_repeat_customer THEN c.lifetime_spend
        ELSE 0::NUMERIC(12, 2)
    END::NUMERIC(12, 2) AS repeat_lifetime_spend,
    CASE
        WHEN NOT c.is_repeat_customer THEN c.lifetime_spend
        ELSE 0::NUMERIC(12, 2)
    END::NUMERIC(12, 2) AS one_time_lifetime_spend,
    c.bnpl_orders_count,
    c.ever_used_bnpl,
    c.first_order_used_bnpl,
    CASE
        WHEN c.ever_used_bnpl THEN 'BNPL User'
        ELSE 'Non-BNPL User'
    END::VARCHAR(20) AS bnpl_customer_segment,
    CASE
        WHEN c.ever_used_bnpl THEN c.customer_unique_id
        ELSE NULL
    END::VARCHAR(32) AS bnpl_customer_id,

    -- RFM Scoring & Lifecycle Segmentation
    c.recency_days,
    c.r_score,
    c.f_score,
    c.m_score,
    (c.r_score::TEXT || '-' || c.f_score::TEXT || '-' || c.m_score::TEXT)::VARCHAR(5) AS rfm_cell,
    c.rfm_segment,
    CASE c.rfm_segment
        WHEN 'Champions' THEN 1
        WHEN 'Loyal Customers' THEN 2
        WHEN 'Potential Loyalists' THEN 3
        WHEN 'New Customers' THEN 4
        WHEN 'At Risk' THEN 5
        ELSE 6
    END::INTEGER AS rfm_segment_sort_order
FROM {{ ref('dim_customers') }} c
