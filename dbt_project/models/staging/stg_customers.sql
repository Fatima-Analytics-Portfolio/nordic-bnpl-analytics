SELECT
    TRIM(customer_id)::VARCHAR(32) AS customer_id,
    TRIM(customer_unique_id)::VARCHAR(32) AS customer_unique_id,
    LPAD(TRIM(customer_zip_code_prefix::TEXT), 5, '0')::VARCHAR(5) AS customer_zip_code_prefix,
    INITCAP(TRIM(customer_city))::VARCHAR(100) AS customer_city,
    UPPER(TRIM(customer_state))::VARCHAR(2) AS customer_state
FROM {{ source('olist_raw', 'olist_customers_dataset') }}
