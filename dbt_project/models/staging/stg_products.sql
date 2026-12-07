WITH products AS (
    SELECT
        TRIM(product_id)::VARCHAR(32) AS product_id,
        NULLIF(LOWER(TRIM(product_category_name)), '') AS raw_category_name,
        product_name_lenght::INTEGER AS product_name_length,
        product_description_lenght::INTEGER AS product_description_length,
        product_photos_qty::INTEGER AS product_photos_qty,
        product_weight_g::INTEGER AS product_weight_g,
        product_length_cm::INTEGER AS product_length_cm,
        product_height_cm::INTEGER AS product_height_cm,
        product_width_cm::INTEGER AS product_width_cm
    FROM {{ source('olist_raw', 'olist_products_dataset') }}
)

SELECT
    p.product_id,
    COALESCE(p.raw_category_name, 'uncategorized')::VARCHAR(100) AS product_category_name_pt,
    COALESCE(
        t.product_category_name_english,
        CASE
            WHEN p.raw_category_name IS NULL THEN 'uncategorized'
            ELSE p.raw_category_name
        END
    )::VARCHAR(100) AS product_category_name_en,
    p.product_name_length,
    p.product_description_length,
    p.product_photos_qty,
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    (p.product_length_cm * p.product_height_cm * p.product_width_cm)::INTEGER AS product_volume_cm3
FROM products p
LEFT JOIN {{ ref('stg_product_category_translation') }} t
    ON p.raw_category_name = t.product_category_name
