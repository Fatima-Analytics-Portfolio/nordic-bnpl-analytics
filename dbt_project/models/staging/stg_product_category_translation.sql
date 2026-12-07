SELECT
    LOWER(TRIM(product_category_name))::VARCHAR(100) AS product_category_name,
    LOWER(TRIM(product_category_name_english))::VARCHAR(100) AS product_category_name_english
FROM {{ source('olist_raw', 'product_category_name_translation') }}

UNION

SELECT
    'pc_gamer'::VARCHAR(100) AS product_category_name,
    'pc_gamer'::VARCHAR(100) AS product_category_name_english

UNION

SELECT
    'portateis_cozinha_e_preparadores_de_alimentos'::VARCHAR(100) AS product_category_name,
    'kitchen_portable_appliances'::VARCHAR(100) AS product_category_name_english
