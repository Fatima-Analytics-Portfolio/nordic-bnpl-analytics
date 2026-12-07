WITH cleaned AS (
    SELECT
        TRIM(order_id)::VARCHAR(32) AS order_id,
        payment_sequential::INTEGER AS payment_sequential,
        LOWER(TRIM(payment_type))::VARCHAR(32) AS payment_type,
        payment_installments::INTEGER AS raw_payment_installments,
        CASE
            WHEN LOWER(TRIM(payment_type)) = 'credit_card' AND payment_installments = 0 THEN 1
            ELSE payment_installments
        END::INTEGER AS payment_installments,
        payment_value::NUMERIC(12, 2) AS payment_value
    FROM {{ source('olist_raw', 'olist_order_payments_dataset') }}
)

SELECT
    order_id,
    payment_sequential,
    payment_type,
    raw_payment_installments,
    payment_installments,
    payment_value,
    (payment_type = 'credit_card' AND payment_installments > 1) AS is_bnpl,
    (payment_value <= 0 OR raw_payment_installments = 0 OR payment_type = 'not_defined') AS is_payment_anomaly
FROM cleaned
