SELECT
    TRIM(seller_id)::VARCHAR(32) AS seller_id,
    LPAD(TRIM(seller_zip_code_prefix::TEXT), 5, '0')::VARCHAR(5) AS seller_zip_code_prefix,
    INITCAP(TRIM(seller_city))::VARCHAR(100) AS seller_city,
    UPPER(TRIM(seller_state))::VARCHAR(2) AS seller_state
FROM {{ source('olist_raw', 'olist_sellers_dataset') }}
