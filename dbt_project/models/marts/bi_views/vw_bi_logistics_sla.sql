{{ config(materialized='view') }}

SELECT
    -- Grain & Keys (1 row per order line item)
    o.order_item_sk,
    o.order_id,
    o.order_item_id,
    o.seller_id,
    o.customer_unique_id,
    o.product_id,

    -- Calendar Attributes (from dim_date)
    d.date_key AS purchase_date,
    d.year AS purchase_year,
    d.quarter AS purchase_quarter,
    d.year_month AS purchase_year_month,
    d.month_start_date AS purchase_month_start,
    d.is_full_dataset_month,

    -- Seller & Route Dimensions (from dim_sellers & dim_customers)
    s.seller_city,
    s.seller_state,
    s.seller_region,
    c.customer_city,
    c.customer_state,
    c.customer_region,
    (s.seller_state || ' -> ' || c.customer_state)::VARCHAR(12) AS shipping_route,
    (s.seller_region || ' -> ' || c.customer_region)::VARCHAR(35) AS regional_corridor,

    -- Product Category (from dim_products)
    pr.product_category_name_en,

    -- Order & SLA Status Flags
    o.order_status,
    o.is_bnpl,
    o.has_chronological_anomaly,
    o.is_late_delivery,
    o.is_late_seller_dispatch,
    CASE
        WHEN o.is_late_delivery IS TRUE THEN 'Late (SLA Breach)'
        WHEN o.is_late_delivery IS FALSE THEN 'On-Time'
        ELSE 'In Transit / Undelivered'
    END::VARCHAR(30) AS delivery_sla_status,

    -- Looker Studio Order-Distinct Helpers (prevent multi-item double counting)
    CASE WHEN o.order_delivered_customer_date IS NOT NULL THEN o.order_id ELSE NULL END::VARCHAR(32) AS delivered_order_id,
    CASE WHEN o.is_late_delivery IS TRUE THEN o.order_id ELSE NULL END::VARCHAR(32) AS late_order_id,
    CASE WHEN o.is_late_delivery IS FALSE THEN o.order_id ELSE NULL END::VARCHAR(32) AS on_time_order_id,
    CASE WHEN o.is_late_seller_dispatch IS TRUE THEN o.order_id ELSE NULL END::VARCHAR(32) AS late_dispatch_order_id,
    CASE WHEN o.is_one_star_review IS TRUE THEN o.order_id ELSE NULL END::VARCHAR(32) AS one_star_order_id,

    -- Delivery Durations & SLA Variance Buckets
    o.sla_variance_days,
    CASE
        WHEN o.sla_variance_days IS NULL THEN 'Undelivered'
        WHEN o.sla_variance_days <= -15 THEN 'Early (15+ days)'
        WHEN o.sla_variance_days BETWEEN -14 AND -8 THEN 'Early (8-14 days)'
        WHEN o.sla_variance_days BETWEEN -7 AND -1 THEN 'Early (1-7 days)'
        WHEN o.sla_variance_days = 0 THEN 'On Time (0 days)'
        WHEN o.sla_variance_days BETWEEN 1 AND 3 THEN 'Late (1-3 days)'
        WHEN o.sla_variance_days BETWEEN 4 AND 7 THEN 'Late (4-7 days)'
        WHEN o.sla_variance_days BETWEEN 8 AND 14 THEN 'Late (8-14 days)'
        ELSE 'Severely Late (15+ days)'
    END::VARCHAR(30) AS sla_variance_bucket,
    CASE
        WHEN o.sla_variance_days IS NULL THEN 9
        WHEN o.sla_variance_days <= -15 THEN 1
        WHEN o.sla_variance_days BETWEEN -14 AND -8 THEN 2
        WHEN o.sla_variance_days BETWEEN -7 AND -1 THEN 3
        WHEN o.sla_variance_days = 0 THEN 4
        WHEN o.sla_variance_days BETWEEN 1 AND 3 THEN 5
        WHEN o.sla_variance_days BETWEEN 4 AND 7 THEN 6
        WHEN o.sla_variance_days BETWEEN 8 AND 14 THEN 7
        ELSE 8
    END::INTEGER AS sla_bucket_sort_order,
    o.seller_handoff_days,
    o.transit_days,
    o.total_delivery_days,

    -- Customer Satisfaction & Freight Financials
    o.review_score,
    o.is_one_star_review,
    o.item_price,
    o.freight_value,
    o.item_total_value
FROM {{ ref('fct_orders') }} o
INNER JOIN {{ ref('dim_sellers') }} s
    ON o.seller_id = s.seller_id
INNER JOIN {{ ref('dim_date') }} d
    ON o.purchase_date_key = d.date_key
INNER JOIN {{ ref('dim_products') }} pr
    ON o.product_id = pr.product_id
INNER JOIN {{ ref('dim_customers') }} c
    ON o.customer_unique_id = c.customer_unique_id
