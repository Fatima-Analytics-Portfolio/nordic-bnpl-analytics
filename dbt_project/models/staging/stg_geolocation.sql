WITH filtered AS (
    SELECT
        LPAD(TRIM(geolocation_zip_code_prefix::TEXT), 5, '0')::VARCHAR(5) AS zip_code_prefix,
        geolocation_lat,
        geolocation_lng
    FROM {{ source('olist_raw', 'olist_geolocation_dataset') }}
    WHERE geolocation_lat BETWEEN -35.0 AND 7.0
      AND geolocation_lng BETWEEN -75.0 AND -32.0
)

SELECT
    zip_code_prefix,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY geolocation_lat)::NUMERIC, 6)::NUMERIC(9, 6) AS lat,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY geolocation_lng)::NUMERIC, 6)::NUMERIC(9, 6) AS lng
FROM filtered
GROUP BY zip_code_prefix
