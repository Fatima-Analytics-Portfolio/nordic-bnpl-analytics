WITH source AS (
    SELECT * FROM {{ source('olist_raw', 'olist_orders_dataset') }}
),

typed AS (
    SELECT
        TRIM(order_id)::VARCHAR(32) AS order_id,
        TRIM(customer_id)::VARCHAR(32) AS customer_id,
        LOWER(TRIM(order_status))::VARCHAR(20) AS order_status,
        NULLIF(TRIM(order_purchase_timestamp), '')::TIMESTAMP AS order_purchase_timestamp,
        NULLIF(TRIM(order_approved_at), '')::TIMESTAMP AS order_approved_at,
        NULLIF(TRIM(order_delivered_carrier_date), '')::TIMESTAMP AS order_delivered_carrier_date,
        NULLIF(TRIM(order_delivered_customer_date), '')::TIMESTAMP AS order_delivered_customer_date,
        NULLIF(TRIM(order_estimated_delivery_date), '')::TIMESTAMP AS order_estimated_delivery_date
    FROM source
)

SELECT
    order_id,
    customer_id,
    order_status,
    order_purchase_timestamp,
    order_approved_at,
    order_delivered_carrier_date,
    order_delivered_customer_date,
    order_estimated_delivery_date,
    (
        (order_delivered_carrier_date IS NOT NULL AND order_approved_at IS NOT NULL AND order_delivered_carrier_date < order_approved_at)
        OR (order_delivered_carrier_date IS NOT NULL AND order_purchase_timestamp IS NOT NULL AND order_delivered_carrier_date < order_purchase_timestamp)
        OR (order_delivered_customer_date IS NOT NULL AND order_delivered_carrier_date IS NOT NULL AND order_delivered_customer_date < order_delivered_carrier_date)
    ) AS has_chronological_anomaly
FROM typed
