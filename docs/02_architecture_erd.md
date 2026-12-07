# 02 — Data Warehouse Architecture & Star Schema ERD

**Project:** Nordic E-Commerce & BNPL Analytics (`nordic-bnpl-analytics`)  
**Target Warehouse:** PostgreSQL (Neon Serverless Free Tier, 500 MB limit)  
**Transformation Engine:** dbt Core (`dbt-postgres`)  
**Input Specification:** [01_discovery_report.md](file:///e:/nordic-bnpl-analytics/docs/01_discovery_report.md)  
**Architecture Date:** 2026-12-07

---

## 1. Medallion Architecture Overview (PostgreSQL on Neon)

To ensure clean separation of concerns, prevent multi-row join fan-out, and stay comfortably within Neon's **500 MB** free-tier storage limit, the warehouse uses a 3-layer Medallion architecture across dedicated PostgreSQL schemas:

```mermaid
flowchart LR
    subgraph SRC["Source Files (Local)"]
        CSV["9 Olist CSV Files<br/>1,550,829 rows"]
    end

    subgraph BRONZE["Bronze: raw schema (Tables)"]
        RAW["raw.olist_* (8 tables)<br/>raw.product_category_name_translation"]
    end

    subgraph SILVER["Silver: staging schema (Views + Ephemeral)"]
        STG["stg_orders, stg_customers<br/>stg_order_items, stg_order_payments<br/>stg_order_reviews, stg_products<br/>stg_sellers, stg_geolocation<br/>stg_product_category_translation"]
        INT["int_order_payments (1 row/order)<br/>int_order_reviews (1 row/order)<br/>int_customer_metrics (RFM & cohorts)"]
    end

    subgraph GOLD["Gold: marts schema (Tables + Indexes)"]
        FCT["fct_orders (112,650 rows)<br/>fct_payments (103,886 rows)"]
        DIM["dim_customers (96,096 rows)<br/>dim_products (32,951 rows)<br/>dim_sellers (3,095 rows)<br/>dim_date (1,096 rows)"]
    end

    subgraph BI["Consumption Layer"]
        LOOKER["vw_bi_* Views<br/>Looker Studio (3 Pages)"]
        GENAI["schema.yml + Neon<br/>Ask Data GenAI App"]
    end

    CSV -->|"load_to_postgres.py"| RAW
    RAW --> STG
    STG --> INT
    STG --> FCT
    STG --> DIM
    INT --> FCT
    INT --> DIM
    FCT --> LOOKER
    DIM --> LOOKER
    FCT --> GENAI
    DIM --> GENAI
```

### Layer Materialization & Storage Strategy

| Layer | PostgreSQL Schema | dbt Materialization | Purpose & Governance |
|---|---|---|---|
| **Bronze** | `raw` | Physical `TABLE` (via `psycopg2` batch load) | Exact 1:1 mirror of all 9 Olist CSVs (`1,550,829` rows). Immutable source of truth; no transformations applied. |
| **Silver (Staging)** | `staging` | `VIEW` | Type casting, typo fixes (`lenght` → `length`), zero-padded `VARCHAR(5)` zip codes, English category imputation, geolocation outlier filtering & median deduplication (`1,000,163` → `19,015` rows). Stored as views to minimize Neon disk usage. |
| **Silver (Intermediate)** | `staging` (or `ephemeral`) | `EPHEMERAL` (CTEs) | Pre-aggregations to `order_id` or `customer_unique_id` grain (`int_order_payments`, `int_order_reviews`, `int_customer_metrics`) that eliminate M:N fan-out before joining into Gold marts. |
| **Gold (Marts)** | `marts` | Physical `TABLE` (with B-tree indexes) | Dimensional Star Schema (`fct_orders`, `fct_payments`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_date`) optimized for sub-second Looker Studio queries and Gemini Text-to-SQL. |

---

## 2. Bronze Layer Specification (`raw` Schema)

The Bronze layer loads all 9 raw CSV files into `raw.*` tables with exact source column names and types (dates loaded as `TIMESTAMP` or raw `TEXT` cast cleanly in Silver, zip prefixes explicitly loaded as `VARCHAR(5)` or `LPAD(..., 5, '0')` to prevent leading-zero stripping):

| Bronze Table | Source File | Expected Rows | Natural Key |
|---|---|---:|---|
| `raw.olist_orders_dataset` | `olist_orders_dataset.csv` | 99,441 | `order_id` |
| `raw.olist_customers_dataset` | `olist_customers_dataset.csv` | 99,441 | `customer_id` |
| `raw.olist_order_items_dataset` | `olist_order_items_dataset.csv` | 112,650 | `(order_id, order_item_id)` |
| `raw.olist_order_payments_dataset` | `olist_order_payments_dataset.csv` | 103,886 | `(order_id, payment_sequential)` |
| `raw.olist_order_reviews_dataset` | `olist_order_reviews_dataset.csv` | 99,224 | `(review_id, order_id)` |
| `raw.olist_products_dataset` | `olist_products_dataset.csv` | 32,951 | `product_id` |
| `raw.olist_sellers_dataset` | `olist_sellers_dataset.csv` | 3,095 | `seller_id` |
| `raw.olist_geolocation_dataset` | `olist_geolocation_dataset.csv` | 1,000,163 | None (multi-sample) |
| `raw.product_category_name_translation` | `product_category_name_translation.csv` | 71 | `product_category_name` |

---

## 3. Silver Layer Specification (`staging` Schema & Ephemeral Helpers)

### 3.1 Staging Views (`stg_*`)

| Model | Source Table(s) | Cleaning & Transformation Rules |
|---|---|---|
| `stg_orders` | `raw.olist_orders_dataset` | Cast all 5 date columns to `TIMESTAMP`; lowercase/trim `order_status`; add `has_chronological_anomaly` (`TRUE` when `carrier < approved`, `carrier < purchase`, or `delivered_customer < carrier` — flagging the 1,359 / 166 / 23 inverted orders without dropping them). |
| `stg_customers` | `raw.olist_customers_dataset` | Preserve `customer_zip_code_prefix` via `LPAD(TRIM(customer_zip_code_prefix::TEXT), 5, '0')`; trim city/state; retain both `customer_id` (order token) and `customer_unique_id` (true customer). |
| `stg_order_items` | `raw.olist_order_items_dataset` | Cast `price` and `freight_value` to `NUMERIC(12,2)`; cast `shipping_limit_date` to `TIMESTAMP`; compute `item_total_value = price + freight_value`. |
| `stg_order_payments` | `raw.olist_order_payments_dataset` | Cast `payment_value` to `NUMERIC(12,2)`; normalize `payment_installments` (`CASE WHEN payment_type = 'credit_card' AND payment_installments = 0 THEN 1 ELSE payment_installments END`); add `is_bnpl = (payment_type = 'credit_card' AND payment_installments > 1)`; add `is_payment_anomaly = (payment_value <= 0 OR raw_installments = 0 OR payment_type = 'not_defined')`. |
| `stg_order_reviews` | `raw.olist_order_reviews_dataset` | Cast `review_creation_date` and `review_answer_timestamp` to `TIMESTAMP`; cast `review_score` to `INTEGER`; retain `(review_id, order_id)` composite identity. |
| `stg_products` | `raw.olist_products_dataset`, `stg_product_category_translation` | Rename `product_name_lenght` → `product_name_length` and `product_description_lenght` → `product_description_length`; compute `product_volume_cm3 = product_length_cm * product_height_cm * product_width_cm`; `LEFT JOIN` category translations and impute the 2 missing Portuguese labels (`pc_gamer` → `'pc_gamer'`, `portateis_cozinha_e_preparadores_de_alimentos` → `'kitchen_portable_appliances'`); coalesce `NULL` categories to `'uncategorized'`. |
| `stg_sellers` | `raw.olist_sellers_dataset` | Preserve `seller_zip_code_prefix` via `LPAD(..., 5, '0')`; trim/standardize city and uppercase 2-letter state. |
| `stg_geolocation` | `raw.olist_geolocation_dataset` | Filter out 29 non-Brazil coordinate outliers (`geolocation_lat BETWEEN -35.0 AND 7.0 AND geolocation_lng BETWEEN -75.0 AND -32.0`); aggregate `1,000,163` rows to **1 row per `zip_code_prefix`** (`19,015` rows) using `PERCENTILE_CONT(0.5)` median `lat`/`lng`. |
| `stg_product_category_translation` | `raw.product_category_name_translation` | Clean category strings and `UNION` the 2 missing mappings (`pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos`) so all 73 non-null categories resolve cleanly. |

### 3.2 Intermediate Fan-Out Prevention Models (`int_*`, Ephemeral)

| Model | Grain | Purpose |
|---|---|---|
| `int_order_payments` | 1 row per `order_id` (`99,440` rows) | Aggregates `SUM(payment_value) AS order_payment_total`, `MAX(payment_installments) AS max_installments`, `BOOL_OR(is_bnpl) AS is_bnpl`, and derives `primary_payment_type` (highest `payment_value` tender per order). |
| `int_order_reviews` | 1 row per `order_id` (`98,673` rows) | Deduplicates multi-review orders (547 orders) by computing `ROUND(AVG(review_score), 2) AS avg_review_score` and selecting the latest `review_score` / `review_creation_date` via `ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY review_creation_date DESC, review_answer_timestamp DESC)`. |
| `int_customer_metrics` | 1 row per `customer_unique_id` (`96,096` rows) | Computes `first_order_date`, `last_order_date`, `total_orders`, `delivered_orders`, `lifetime_spend`, `bnpl_orders_count`, `first_order_used_bnpl`, RFM scores (`1–5` quintiles relative to dataset max date `'2018-10-17'`), and `rfm_segment`. |

---

## 4. Gold Layer Star Schema & Explicit Grain Definitions (`marts` Schema)

> [!IMPORTANT]
> **Fan-Out Prevention Guarantee:** Fact tables have strictly defined grains. Order-level payment attributes carried on `fct_orders` (`order_payment_total`) must NEVER be summed across line items; payment volume queries must aggregate `fct_payments`, while item GMV/freight queries aggregate `fct_orders`.

### 4.1 Fact Tables

#### 1. `marts.fct_orders`
- **Grain:** **One row per order line item (`order_id` + `order_item_id`)** — `112,650` rows covering all `98,666` orders with items (including 100% of the `96,478` delivered orders; the `775` itemless orders are mostly `unavailable`/`canceled` and remain captured in `fct_payments`).
- **Primary Key:** `order_item_sk` (`VARCHAR(32)` — MD5 hash of `order_id || '-' || order_item_id`).
- **Natural Composite Key:** `(order_id, order_item_id)` (`UNIQUE NOT NULL`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `order_item_sk` | `VARCHAR(32)` | **PK**, `NOT NULL` | Surrogate primary key (`md5(order_id \|\| '-' \|\| order_item_id)`). |
| `order_id` | `VARCHAR(32)` | `NOT NULL` | Degenerate order identifier (use `COUNT(DISTINCT order_id)` for order counts). |
| `order_item_id` | `INTEGER` | `NOT NULL` | Sequential line-item number within order (`1..21`). |
| `customer_unique_id` | `VARCHAR(32)` | **FK** → `dim_customers`, `NOT NULL` | True unique customer identifier across repeat purchases. |
| `product_id` | `VARCHAR(32)` | **FK** → `dim_products`, `NOT NULL` | Purchased product SKU. |
| `seller_id` | `VARCHAR(32)` | **FK** → `dim_sellers`, `NOT NULL` | Fulfilling merchant identifier. |
| `purchase_date_key` | `DATE` | **FK** → `dim_date`, `NOT NULL` | Calendar date of `order_purchase_timestamp` (`DATE_TRUNC('day', ...)::DATE`). |
| `order_status` | `VARCHAR(20)` | `NOT NULL` | Lifecycle status (`delivered`, `shipped`, `canceled`, etc.). |
| `order_purchase_timestamp` | `TIMESTAMP` | `NOT NULL` | Exact customer checkout timestamp. |
| `order_approved_at` | `TIMESTAMP` | Nullable | Payment approval timestamp. |
| `order_delivered_carrier_date` | `TIMESTAMP` | Nullable | Carrier handoff timestamp. |
| `order_delivered_customer_date` | `TIMESTAMP` | Nullable | Actual customer delivery timestamp. |
| `order_estimated_delivery_date` | `TIMESTAMP` | `NOT NULL` | Promised delivery SLA timestamp. |
| `shipping_limit_date` | `TIMESTAMP` | `NOT NULL` | Merchant dispatch deadline per item. |
| `item_price` | `NUMERIC(12,2)` | `NOT NULL` | Item unit/line GMV (additive across `fct_orders`, raw `BRL`). |
| `freight_value` | `NUMERIC(12,2)` | `NOT NULL` | Item shipping fee (additive across `fct_orders`, raw `BRL`). |
| `item_total_value` | `NUMERIC(12,2)` | `NOT NULL` | `item_price + freight_value` (additive across `fct_orders`). |
| `is_bnpl` | `BOOLEAN` | `NOT NULL` | `TRUE` if order used credit card installments (`max_installments > 1`). |
| `primary_payment_type` | `VARCHAR(32)` | Nullable | Dominant payment method for the order (`credit_card`, `boleto`, `voucher`, `debit_card`). |
| `max_installments` | `INTEGER` | Nullable | Maximum installment count on the order (`1..24`). |
| `order_payment_total` | `NUMERIC(12,2)` | Nullable | Order-level total paid (non-additive across line items; use `fct_payments` to sum GPV). |
| `sla_variance_days` | `NUMERIC(8,2)` | Nullable | `(order_delivered_customer_date::DATE - order_estimated_delivery_date::DATE)`; negative = early, positive = late days. |
| `is_late_delivery` | `BOOLEAN` | Nullable | `TRUE` when `order_delivered_customer_date > order_estimated_delivery_date`. |
| `seller_handoff_days` | `NUMERIC(8,2)` | Nullable | Hours from `order_approved_at` to `order_delivered_carrier_date` divided by `24.0` (NULL if chronological anomaly). |
| `transit_days` | `NUMERIC(8,2)` | Nullable | Hours from `order_delivered_carrier_date` to `order_delivered_customer_date` divided by `24.0` (NULL if negative). |
| `total_delivery_days` | `NUMERIC(8,2)` | Nullable | Hours from `order_purchase_timestamp` to `order_delivered_customer_date` divided by `24.0`. |
| `is_late_seller_dispatch` | `BOOLEAN` | Nullable | `TRUE` when `order_delivered_carrier_date > shipping_limit_date`. |
| `review_score` | `NUMERIC(3,2)` | Nullable | Order satisfaction score (`1.00–5.00`) from deduplicated `int_order_reviews`. |
| `is_one_star_review` | `BOOLEAN` | Nullable | `TRUE` when `review_score = 1`. |
| `has_chronological_anomaly` | `BOOLEAN` | `NOT NULL` | `TRUE` if source timestamps exhibit inverted order (e.g., carrier handoff before approval). |

---

#### 2. `marts.fct_payments`
- **Grain:** **One row per payment tender sequence (`order_id` + `payment_sequential`)** — `103,886` rows across `99,440` orders.
- **Primary Key:** `payment_sk` (`VARCHAR(32)` — MD5 hash of `order_id || '-' || payment_sequential`).
- **Natural Composite Key:** `(order_id, payment_sequential)` (`UNIQUE NOT NULL`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `payment_sk` | `VARCHAR(32)` | **PK**, `NOT NULL` | Surrogate primary key (`md5(order_id \|\| '-' \|\| payment_sequential)`). |
| `order_id` | `VARCHAR(32)` | `NOT NULL` | Degenerate order identifier (links logically to `fct_orders.order_id`). |
| `payment_sequential` | `INTEGER` | `NOT NULL` | Payment tender sequence index (`1..29`) within the order. |
| `customer_unique_id` | `VARCHAR(32)` | **FK** → `dim_customers`, `NOT NULL` | True unique customer identifier. |
| `purchase_date_key` | `DATE` | **FK** → `dim_date`, `NOT NULL` | Calendar date of order purchase. |
| `order_status` | `VARCHAR(20)` | `NOT NULL` | Order lifecycle status from `stg_orders`. |
| `payment_type` | `VARCHAR(32)` | `NOT NULL` | Raw tender type (`credit_card`, `boleto`, `voucher`, `debit_card`, `not_defined`). |
| `nordic_payment_method` | `VARCHAR(50)` | `NOT NULL` | Nordic domain mapping: `BNPL Installments`, `Card Pay Now`, `30-Day Invoice / Bank Transfer`, `Instant Debit`, `Promotional Voucher`, `Unclassified`. |
| `payment_installments` | `INTEGER` | `NOT NULL` | Normalized installment count (`1..24`; raw `0` on `credit_card` normalized to `1`). |
| `installment_tier` | `VARCHAR(25)` | `NOT NULL` | Bucketed term: `Upfront (1x)`, `Short-Term (2-3x)`, `Mid-Term (4-6x)`, `Extended (7-12x)`, `Long-Term (>12x)`. |
| `payment_value` | `NUMERIC(12,2)` | `NOT NULL` | Tender amount paid (natively additive across `fct_payments` for Gross Payment Volume). |
| `is_bnpl` | `BOOLEAN` | `NOT NULL` | `TRUE` when `payment_type = 'credit_card' AND payment_installments > 1`. |
| `is_order_bnpl` | `BOOLEAN` | `NOT NULL` | `TRUE` if any tender sequence for `order_id` uses BNPL installments. |
| `is_payment_anomaly` | `BOOLEAN` | `NOT NULL` | `TRUE` for rows with `payment_value <= 0`, `payment_type = 'not_defined'`, or raw `installments = 0`. |

---

### 4.2 Dimension Tables

#### 1. `marts.dim_customers`
- **Grain:** **One row per unique customer (`customer_unique_id`)** — `96,096` rows.
- **Primary Key:** `customer_unique_id` (`VARCHAR(32)`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `customer_unique_id` | `VARCHAR(32)` | **PK**, `NOT NULL` | True unique customer identifier across all orders. |
| `customer_zip_code_prefix` | `VARCHAR(5)` | `NOT NULL` | Zero-padded 5-character postal prefix from latest order. |
| `customer_city` | `VARCHAR(100)` | `NOT NULL` | Standardized customer city name. |
| `customer_state` | `VARCHAR(2)` | `NOT NULL` | 2-letter state code. |
| `customer_region` | `VARCHAR(30)` | `NOT NULL` | Macro geographic region (`Southeast`, `South`, `Northeast`, `Central-West`, `North`). |
| `customer_lat` | `NUMERIC(9,6)` | Nullable | Median latitude from `stg_geolocation` (NULL for 157 unmatched zips). |
| `customer_lng` | `NUMERIC(9,6)` | Nullable | Median longitude from `stg_geolocation`. |
| `first_order_date` | `DATE` | `NOT NULL` | Date of customer's first purchase. |
| `last_order_date` | `DATE` | `NOT NULL` | Date of customer's most recent purchase. |
| `cohort_month` | `DATE` | `NOT NULL` | Acquisition cohort month (`DATE_TRUNC('month', first_order_date)::DATE`). |
| `total_orders` | `INTEGER` | `NOT NULL` | Count of all orders placed by customer (`1..17`). |
| `delivered_orders` | `INTEGER` | `NOT NULL` | Count of delivered orders placed by customer. |
| `is_repeat_customer` | `BOOLEAN` | `NOT NULL` | `TRUE` when `delivered_orders >= 2` (or `total_orders >= 2` flagged separately). |
| `lifetime_spend` | `NUMERIC(12,2)` | `NOT NULL` | Realized cumulative `payment_value` across customer orders. |
| `bnpl_orders_count` | `INTEGER` | `NOT NULL` | Number of orders where customer used BNPL installments. |
| `ever_used_bnpl` | `BOOLEAN` | `NOT NULL` | `TRUE` if `bnpl_orders_count >= 1`. |
| `first_order_used_bnpl` | `BOOLEAN` | `NOT NULL` | `TRUE` if customer's acquisition order used BNPL installments. |
| `recency_days` | `INTEGER` | `NOT NULL` | Days elapsed between `last_order_date` and `'2018-10-17'` (dataset cutoff). |
| `r_score` | `INTEGER` | `NOT NULL` | Recency quintile (`1–5`, where `5` = most recent). |
| `f_score` | `INTEGER` | `NOT NULL` | Frequency score (`1–5`, tiered on `total_orders` due to 96.9% 1x buyers). |
| `m_score` | `INTEGER` | `NOT NULL` | Monetary quintile (`1–5`, where `5` = highest `lifetime_spend`). |
| `rfm_segment` | `VARCHAR(30)` | `NOT NULL` | Business segment (`Champions`, `Loyal Customers`, `Potential Loyalists`, `New Customers`, `At Risk`, `Hibernating`). |

#### 2. `marts.dim_products`
- **Grain:** **One row per product (`product_id`)** — `32,951` rows.
- **Primary Key:** `product_id` (`VARCHAR(32)`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `product_id` | `VARCHAR(32)` | **PK**, `NOT NULL` | Unique product SKU identifier. |
| `product_category_name_pt` | `VARCHAR(100)` | `NOT NULL` | Original Portuguese category name (`'uncategorized'` if NULL). |
| `product_category_name_en` | `VARCHAR(100)` | `NOT NULL` | English category name (all 73 categories mapped + `'uncategorized'`). |
| `product_name_length` | `INTEGER` | Nullable | Character length of product title (source typo fixed). |
| `product_description_length` | `INTEGER` | Nullable | Character length of product description (source typo fixed). |
| `product_photos_qty` | `INTEGER` | Nullable | Number of product listing photos. |
| `product_weight_g` | `INTEGER` | Nullable | Product weight in grams. |
| `product_length_cm` | `INTEGER` | Nullable | Package length in cm. |
| `product_height_cm` | `INTEGER` | Nullable | Package height in cm. |
| `product_width_cm` | `INTEGER` | Nullable | Package width in cm. |
| `product_volume_cm3` | `INTEGER` | Nullable | Computed cubic volume (`length * height * width`). |

#### 3. `marts.dim_sellers`
- **Grain:** **One row per seller (`seller_id`)** — `3,095` rows.
- **Primary Key:** `seller_id` (`VARCHAR(32)`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `seller_id` | `VARCHAR(32)` | **PK**, `NOT NULL` | Unique merchant identifier. |
| `seller_zip_code_prefix` | `VARCHAR(5)` | `NOT NULL` | Zero-padded 5-character postal prefix. |
| `seller_city` | `VARCHAR(100)` | `NOT NULL` | Standardized merchant city. |
| `seller_state` | `VARCHAR(2)` | `NOT NULL` | 2-letter state code (`SP` = 59.74% of sellers). |
| `seller_region` | `VARCHAR(30)` | `NOT NULL` | Macro geographic region. |
| `seller_lat` | `NUMERIC(9,6)` | Nullable | Median latitude from `stg_geolocation` (NULL for 7 unmatched zips). |
| `seller_lng` | `NUMERIC(9,6)` | Nullable | Median longitude from `stg_geolocation`. |

#### 4. `marts.dim_date`
- **Grain:** **One row per calendar day (`date_key`)** — `1,096` rows (`2016-01-01` through `2018-12-31`).
- **Primary Key:** `date_key` (`DATE`).

| Column | Type | Key / Constraint | Description & Business Logic |
|---|---|---|---|
| `date_key` | `DATE` | **PK**, `NOT NULL` | Native PostgreSQL calendar date (optimal for Looker Studio & Text-to-SQL). |
| `year` | `INTEGER` | `NOT NULL` | Calendar year (`2016–2018`). |
| `quarter` | `INTEGER` | `NOT NULL` | Calendar quarter (`1–4`). |
| `month_num` | `INTEGER` | `NOT NULL` | Month number (`1–12`). |
| `month_name` | `VARCHAR(15)` | `NOT NULL` | Full month name (`January`–`December`). |
| `year_month` | `VARCHAR(7)` | `NOT NULL` | `YYYY-MM` label for trend axes. |
| `month_start_date` | `DATE` | `NOT NULL` | First day of month (`DATE_TRUNC('month', date_key)::DATE`) for cohort grouping. |
| `week_of_year` | `INTEGER` | `NOT NULL` | ISO week number (`1–53`). |
| `day_of_week` | `INTEGER` | `NOT NULL` | ISO day of week (`1` = Monday .. `7` = Sunday). |
| `day_name` | `VARCHAR(15)` | `NOT NULL` | Weekday name. |
| `is_weekend` | `BOOLEAN` | `NOT NULL` | `TRUE` for Saturday/Sunday. |
| `is_full_dataset_month` | `BOOLEAN` | `NOT NULL` | `TRUE` for `2017-01-01` through `2018-08-31` (excludes sparse boundary months). |

---

## 5. Star Schema Entity-Relationship Diagram (Mermaid.js)

```mermaid
erDiagram
    dim_customers ||--o{ fct_orders : "customer_unique_id (1:N)"
    dim_products ||--o{ fct_orders : "product_id (1:N)"
    dim_sellers ||--o{ fct_orders : "seller_id (1:N)"
    dim_date ||--o{ fct_orders : "purchase_date_key (1:N)"
    dim_customers ||--o{ fct_payments : "customer_unique_id (1:N)"
    dim_date ||--o{ fct_payments : "purchase_date_key (1:N)"

    fct_orders {
        varchar order_item_sk PK "MD5 surrogate key"
        varchar order_id "Degenerate order key"
        integer order_item_id "Line item index 1..21"
        varchar customer_unique_id FK "Links to dim_customers"
        varchar product_id FK "Links to dim_products"
        varchar seller_id FK "Links to dim_sellers"
        date purchase_date_key FK "Links to dim_date"
        varchar order_status "delivered, shipped, canceled, etc."
        timestamp order_purchase_timestamp
        timestamp order_approved_at
        timestamp order_delivered_carrier_date
        timestamp order_delivered_customer_date
        timestamp order_estimated_delivery_date
        timestamp shipping_limit_date
        numeric item_price "Additive line item GMV"
        numeric freight_value "Additive line item freight"
        numeric item_total_value "item_price + freight_value"
        boolean is_bnpl "Order used installments > 1"
        varchar primary_payment_type
        integer max_installments
        numeric order_payment_total "Order-level payment total"
        numeric sla_variance_days "Actual minus estimated days"
        boolean is_late_delivery "Delivered after estimated date"
        numeric seller_handoff_days "Approval to carrier days"
        numeric transit_days "Carrier to customer days"
        numeric total_delivery_days "Purchase to customer days"
        boolean is_late_seller_dispatch "Carrier date > shipping_limit_date"
        numeric review_score "Order score 1.00..5.00"
        boolean is_one_star_review
        boolean has_chronological_anomaly
    }

    fct_payments {
        varchar payment_sk PK "MD5 surrogate key"
        varchar order_id "Degenerate order key"
        integer payment_sequential "Sequence 1..29"
        varchar customer_unique_id FK "Links to dim_customers"
        date purchase_date_key FK "Links to dim_date"
        varchar order_status
        varchar payment_type "credit_card, boleto, voucher, debit_card"
        varchar nordic_payment_method "BNPL Installments, Card Pay Now, etc."
        integer payment_installments "Normalized 1..24"
        varchar installment_tier "Upfront 1x, Short 2-3x, Mid 4-6x, etc."
        numeric payment_value "Additive payment volume"
        boolean is_bnpl "credit_card and installments > 1"
        boolean is_order_bnpl "Any tender in order is BNPL"
        boolean is_payment_anomaly "Zero/negative value or not_defined"
    }

    dim_customers {
        varchar customer_unique_id PK "True unique customer ID"
        varchar customer_zip_code_prefix "Zero-padded 5-char code"
        varchar customer_city
        varchar customer_state
        varchar customer_region "Macro region"
        numeric customer_lat "Median latitude"
        numeric customer_lng "Median longitude"
        date first_order_date
        date last_order_date
        date cohort_month
        integer total_orders
        integer delivered_orders
        boolean is_repeat_customer
        numeric lifetime_spend
        integer bnpl_orders_count
        boolean ever_used_bnpl
        boolean first_order_used_bnpl
        integer recency_days
        integer r_score
        integer f_score
        integer m_score
        varchar rfm_segment "Champions, Loyal, At Risk, etc."
    }

    dim_products {
        varchar product_id PK
        varchar product_category_name_pt
        varchar product_category_name_en "Includes imputed & uncategorized"
        integer product_name_length "Typo fixed"
        integer product_description_length "Typo fixed"
        integer product_photos_qty
        integer product_weight_g
        integer product_length_cm
        integer product_height_cm
        integer product_width_cm
        integer product_volume_cm3
    }

    dim_sellers {
        varchar seller_id PK
        varchar seller_zip_code_prefix "Zero-padded 5-char code"
        varchar seller_city
        varchar seller_state
        varchar seller_region "Macro region"
        numeric seller_lat "Median latitude"
        numeric seller_lng "Median longitude"
    }

    dim_date {
        date date_key PK "Calendar date"
        integer year
        integer quarter
        integer month_num
        varchar month_name
        varchar year_month "YYYY-MM"
        date month_start_date
        integer week_of_year
        integer day_of_week
        varchar day_name
        boolean is_weekend
        boolean is_full_dataset_month "2017-01 to 2018-08"
    }
```

---

## 6. Indexing, Data Quality Tests & Downstream Alignment

1. **PostgreSQL Indexes (`post-hook` in dbt Gold Marts):**
   - `fct_orders`: B-tree indexes on `order_id`, `customer_unique_id`, `product_id`, `seller_id`, `purchase_date_key`, and `order_status`.
   - `fct_payments`: B-tree indexes on `order_id`, `customer_unique_id`, `purchase_date_key`, and `is_bnpl`.
   - `dim_customers`: B-tree indexes on `rfm_segment`, `cohort_month`, and `customer_state`.
2. **Planned dbt `schema.yml` Tests (Skill 03):**
   - `unique` + `not_null` on all PKs (`order_item_sk`, `payment_sk`, `customer_unique_id`, `product_id`, `seller_id`, `date_key`).
   - `relationships` tests verifying 100% FK integrity from `fct_orders` and `fct_payments` to all 4 dimension tables.
   - `accepted_values` tests on `order_status`, `payment_type`, `nordic_payment_method`, `installment_tier`, and `rfm_segment`.
3. **Downstream Consumption Readiness (Skills 04 & 05):**
   - Every table and column carries rich Nordic BNPL and logistics descriptions in `schema.yml` for Gemini Text-to-SQL grounding.
   - Pre-joined reporting views (`vw_bi_executive_bnpl`, `vw_bi_customer_rfm`, `vw_bi_logistics_sla`) will sit cleanly on top of `marts.*` without fan-out risk.

---

*End of Architecture Specification. Ready for user approval before committing and proceeding to Skill 03.*
