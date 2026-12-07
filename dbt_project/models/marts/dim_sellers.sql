SELECT
    s.seller_id,
    s.seller_zip_code_prefix,
    s.seller_city,
    s.seller_state,
    {{ brazil_region('s.seller_state') }} AS seller_region,
    g.lat AS seller_lat,
    g.lng AS seller_lng
FROM {{ ref('stg_sellers') }} s
LEFT JOIN {{ ref('stg_geolocation') }} g
    ON s.seller_zip_code_prefix = g.zip_code_prefix
