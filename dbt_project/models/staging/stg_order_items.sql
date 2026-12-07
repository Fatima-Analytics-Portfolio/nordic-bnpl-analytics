SELECT
    TRIM(order_id)::VARCHAR(32) AS order_id,
    order_item_id::INTEGER AS order_item_id,
    TRIM(product_id)::VARCHAR(32) AS product_id,
    TRIM(seller_id)::VARCHAR(32) AS seller_id,
    NULLIF(TRIM(shipping_limit_date), '')::TIMESTAMP AS shipping_limit_date,
    price::NUMERIC(12, 2) AS price,
    freight_value::NUMERIC(12, 2) AS freight_value,
    (price + freight_value)::NUMERIC(12, 2) AS item_total_value
FROM {{ source('olist_raw', 'olist_order_items_dataset') }}
