WITH date_spine AS (
    SELECT
        gs::DATE AS date_key
    FROM generate_series('2016-01-01'::DATE, '2018-12-31'::DATE, INTERVAL '1 day') AS gs
)

SELECT
    date_key,
    EXTRACT(YEAR FROM date_key)::INTEGER AS year,
    EXTRACT(QUARTER FROM date_key)::INTEGER AS quarter,
    EXTRACT(MONTH FROM date_key)::INTEGER AS month_num,
    TO_CHAR(date_key, 'FMMonth')::VARCHAR(15) AS month_name,
    TO_CHAR(date_key, 'YYYY-MM')::VARCHAR(7) AS year_month,
    DATE_TRUNC('month', date_key)::DATE AS month_start_date,
    EXTRACT(WEEK FROM date_key)::INTEGER AS week_of_year,
    EXTRACT(ISODOW FROM date_key)::INTEGER AS day_of_week,
    TO_CHAR(date_key, 'FMDay')::VARCHAR(15) AS day_name,
    (EXTRACT(ISODOW FROM date_key) IN (6, 7)) AS is_weekend,
    (date_key BETWEEN '2017-01-01'::DATE AND '2018-08-31'::DATE) AS is_full_dataset_month
FROM date_spine
