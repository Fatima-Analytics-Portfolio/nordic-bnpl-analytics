WITH aggregated AS (
    SELECT
        order_id,
        SUM(payment_value)::NUMERIC(12, 2) AS order_payment_total,
        MAX(payment_installments)::INTEGER AS max_installments,
        BOOL_OR(is_bnpl) AS is_bnpl
    FROM {{ ref('stg_order_payments') }}
    GROUP BY order_id
),

ranked_tenders AS (
    SELECT
        order_id,
        payment_type,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY payment_value DESC, payment_installments DESC, payment_sequential ASC
        ) AS rn
    FROM {{ ref('stg_order_payments') }}
)

SELECT
    a.order_id,
    a.order_payment_total,
    a.max_installments,
    a.is_bnpl,
    r.payment_type AS primary_payment_type
FROM aggregated a
INNER JOIN ranked_tenders r
    ON a.order_id = r.order_id
   AND r.rn = 1
