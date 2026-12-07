WITH ranked_reviews AS (
    SELECT
        order_id,
        review_score,
        review_creation_date,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY review_creation_date DESC, review_answer_timestamp DESC, review_id ASC
        ) AS rn
    FROM {{ ref('stg_order_reviews') }}
),

avg_reviews AS (
    SELECT
        order_id,
        ROUND(AVG(review_score)::NUMERIC, 2)::NUMERIC(3, 2) AS avg_review_score
    FROM {{ ref('stg_order_reviews') }}
    GROUP BY order_id
)

SELECT
    a.order_id,
    a.avg_review_score,
    r.review_score AS latest_review_score,
    r.review_creation_date AS latest_review_creation_date
FROM avg_reviews a
INNER JOIN ranked_reviews r
    ON a.order_id = r.order_id
   AND r.rn = 1
