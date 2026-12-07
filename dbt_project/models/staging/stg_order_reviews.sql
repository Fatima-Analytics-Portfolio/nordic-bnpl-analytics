SELECT
    TRIM(review_id)::VARCHAR(32) AS review_id,
    TRIM(order_id)::VARCHAR(32) AS order_id,
    review_score::INTEGER AS review_score,
    NULLIF(TRIM(review_comment_title), '') AS review_comment_title,
    NULLIF(TRIM(review_comment_message), '') AS review_comment_message,
    NULLIF(TRIM(review_creation_date), '')::TIMESTAMP AS review_creation_date,
    NULLIF(TRIM(review_answer_timestamp), '')::TIMESTAMP AS review_answer_timestamp
FROM {{ source('olist_raw', 'olist_order_reviews_dataset') }}
