{{
    config(
        post_hook=[
            "CREATE INDEX IF NOT EXISTS idx_fct_payments_order_id ON {{ this }} (order_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_payments_customer_unique_id ON {{ this }} (customer_unique_id)",
            "CREATE INDEX IF NOT EXISTS idx_fct_payments_purchase_date_key ON {{ this }} (purchase_date_key)",
            "CREATE INDEX IF NOT EXISTS idx_fct_payments_is_bnpl ON {{ this }} (is_bnpl)"
        ]
    )
}}

SELECT
    MD5(p.order_id || '-' || p.payment_sequential)::VARCHAR(32) AS payment_sk,
    p.order_id,
    p.payment_sequential,
    c.customer_unique_id,
    DATE_TRUNC('day', o.order_purchase_timestamp)::DATE AS purchase_date_key,
    o.order_status,
    p.payment_type,
    CASE
        WHEN p.payment_type = 'credit_card' AND p.payment_installments > 1 THEN 'BNPL Installments'
        WHEN p.payment_type = 'credit_card' THEN 'Card Pay Now'
        WHEN p.payment_type = 'boleto' THEN '30-Day Invoice / Bank Transfer'
        WHEN p.payment_type = 'debit_card' THEN 'Instant Debit'
        WHEN p.payment_type = 'voucher' THEN 'Promotional Voucher'
        ELSE 'Unclassified'
    END::VARCHAR(50) AS nordic_payment_method,
    p.payment_installments,
    CASE
        WHEN p.payment_installments <= 1 THEN 'Upfront (1x)'
        WHEN p.payment_installments BETWEEN 2 AND 3 THEN 'Short-Term (2-3x)'
        WHEN p.payment_installments BETWEEN 4 AND 6 THEN 'Mid-Term (4-6x)'
        WHEN p.payment_installments BETWEEN 7 AND 12 THEN 'Extended (7-12x)'
        ELSE 'Long-Term (>12x)'
    END::VARCHAR(25) AS installment_tier,
    p.payment_value,
    p.is_bnpl,
    COALESCE(op.is_bnpl, FALSE) AS is_order_bnpl,
    p.is_payment_anomaly
FROM {{ ref('stg_order_payments') }} p
INNER JOIN {{ ref('stg_orders') }} o
    ON p.order_id = o.order_id
INNER JOIN {{ ref('stg_customers') }} c
    ON o.customer_id = c.customer_id
LEFT JOIN {{ ref('int_order_payments') }} op
    ON p.order_id = op.order_id
