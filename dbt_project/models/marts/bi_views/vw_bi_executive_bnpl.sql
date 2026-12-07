{{ config(materialized='view') }}

WITH order_payment_ranked AS (
    SELECT
        p.order_id,
        p.nordic_payment_method,
        p.payment_installments,
        p.is_bnpl,
        ROW_NUMBER() OVER (
            PARTITION BY p.order_id
            ORDER BY p.is_bnpl DESC, p.payment_value DESC, p.payment_installments DESC, p.payment_sequential ASC
        ) AS rn
    FROM {{ ref('fct_payments') }} p
),

order_payment_agg AS (
    SELECT
        p.order_id,
        SUM(p.payment_value)::NUMERIC(12, 2) AS total_order_payment_value,
        COUNT(*)::INTEGER AS payment_tender_count,
        MAX(p.payment_installments)::INTEGER AS max_payment_installments,
        BOOL_OR(p.is_payment_anomaly) AS has_payment_anomaly
    FROM {{ ref('fct_payments') }} p
    GROUP BY p.order_id
)

SELECT
    -- Grain & Keys (1 row per order line item; zero M:N fan-out)
    o.order_item_sk,
    o.order_id,
    o.order_item_id,
    o.customer_unique_id,
    o.product_id,

    -- Calendar Attributes (from dim_date)
    d.date_key AS purchase_date,
    d.year AS purchase_year,
    d.quarter AS purchase_quarter,
    d.month_num AS purchase_month_num,
    d.month_name AS purchase_month_name,
    d.year_month AS purchase_year_month,
    d.month_start_date AS purchase_month_start,
    d.is_weekend,
    d.is_full_dataset_month,

    -- Order & Product Dimensions
    o.order_status,
    pr.product_category_name_en,
    pr.product_category_name_pt,

    -- BNPL & Payment Dimensions (aggregated from fct_payments at order grain)
    o.is_bnpl,
    CASE
        WHEN o.is_bnpl THEN 'BNPL Installments'
        ELSE 'Upfront / Non-BNPL'
    END::VARCHAR(25) AS payment_model,
    COALESCE(opr.nordic_payment_method, 'Unclassified')::VARCHAR(50) AS nordic_payment_method,
    o.primary_payment_type,
    COALESCE(o.max_installments, pa.max_payment_installments, 1)::INTEGER AS max_installments,
    CASE
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) <= 1 THEN 'Upfront (1x)'
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 2 AND 3 THEN 'Short-Term (2-3x)'
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 4 AND 6 THEN 'Mid-Term (4-6x)'
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 7 AND 12 THEN 'Extended (7-12x)'
        ELSE 'Long-Term (>12x)'
    END::VARCHAR(25) AS installment_tier,
    CASE
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) <= 1 THEN 1
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 2 AND 3 THEN 2
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 4 AND 6 THEN 3
        WHEN COALESCE(o.max_installments, pa.max_payment_installments, 1) BETWEEN 7 AND 12 THEN 4
        ELSE 5
    END::INTEGER AS installment_tier_sort_order,
    COALESCE(pa.payment_tender_count, 0)::INTEGER AS payment_tender_count,
    COALESCE(pa.has_payment_anomaly, FALSE) AS has_payment_anomaly,

    -- Looker Studio Order-Distinct Helpers (prevent multi-item double counting)
    CASE WHEN o.is_bnpl THEN o.order_id ELSE NULL END::VARCHAR(32) AS bnpl_order_id,
    CASE WHEN NOT o.is_bnpl THEN o.order_id ELSE NULL END::VARCHAR(32) AS upfront_order_id,

    -- Additive Line-Item Financials (BRL)
    o.item_price,
    o.freight_value,
    o.item_total_value,
    CASE
        WHEN o.is_bnpl THEN o.item_total_value
        ELSE 0::NUMERIC(12, 2)
    END::NUMERIC(12, 2) AS bnpl_item_total_value,
    CASE
        WHEN NOT o.is_bnpl THEN o.item_total_value
        ELSE 0::NUMERIC(12, 2)
    END::NUMERIC(12, 2) AS upfront_item_total_value,

    -- Non-Additive Order-Level Context (never SUM across line items)
    COALESCE(o.order_payment_total, pa.total_order_payment_value, 0::NUMERIC(12, 2)) AS order_payment_total
FROM {{ ref('fct_orders') }} o
INNER JOIN {{ ref('dim_date') }} d
    ON o.purchase_date_key = d.date_key
INNER JOIN {{ ref('dim_products') }} pr
    ON o.product_id = pr.product_id
LEFT JOIN order_payment_ranked opr
    ON o.order_id = opr.order_id
   AND opr.rn = 1
LEFT JOIN order_payment_agg pa
    ON o.order_id = pa.order_id
