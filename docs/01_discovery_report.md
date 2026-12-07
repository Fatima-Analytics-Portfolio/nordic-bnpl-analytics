# 01 — Data Discovery & Business Framing Report

**Project:** Nordic E-Commerce & BNPL Analytics (`nordic-bnpl-analytics`)  
**Source Dataset:** Olist Brazilian E-Commerce Public Dataset (`data/raw/`, 9 CSV files)  
**Discovery Date:** 2026-12-07  

---

## 1. Environment & Git Hygiene

- **Git Initialization:** Initialized repository on branch `main` and configured remote `origin` pointing to `https://github.com/Fatima-Analytics-Portfolio/nordic-bnpl-analytics.git`.
- **`.gitignore` Verification:** Confirmed root [`.gitignore`](file:///e:/nordic-bnpl-analytics/.gitignore) excludes:
  - `data/raw/` (prevents committing 126+ MB of raw CSV files)
  - `.env` and `*.env` (protects secrets and credentials)
  - `__pycache__/`, `*.py[cod]`, `.venv/`, `venv/`, `env/` (Python artifacts and virtual environments)
  - `dbt_project/target/`, `dbt_project/dbt_packages/`, `dbt_project/logs/` (downstream dbt build artifacts)
- **Raw File Inventory:** Verified 9 CSV files in `data/raw/` totaling **1,550,829 rows** across all tables.

---

## 2. Comprehensive Schema & Dataset Inventory

### 2.1 Dataset Overview

| File Name | Rows | Columns | Primary Key Candidate | Grain |
|---|---:|---:|---|---|
| `olist_orders_dataset.csv` | 99,441 | 8 | `order_id` | 1 row per order |
| `olist_customers_dataset.csv` | 99,441 | 5 | `customer_id` | 1 row per order-level customer token |
| `olist_order_items_dataset.csv` | 112,650 | 7 | `(order_id, order_item_id)` | 1 row per line item within an order |
| `olist_order_payments_dataset.csv` | 103,886 | 5 | `(order_id, payment_sequential)` | 1 row per payment tender/sequence within an order |
| `olist_order_reviews_dataset.csv` | 99,224 | 7 | `(review_id, order_id)` | 1 row per review–order pair (`review_id` alone is NOT unique) |
| `olist_products_dataset.csv` | 32,951 | 9 | `product_id` | 1 row per SKU/product |
| `olist_sellers_dataset.csv` | 3,095 | 4 | `seller_id` | 1 row per merchant/seller |
| `olist_geolocation_dataset.csv` | 1,000,163 | 5 | None (many rows per `zip_code_prefix`) | Multiple lat/lng coordinate samples per zip prefix |
| `product_category_name_translation.csv` | 71 | 2 | `product_category_name` | 1 row per Portuguese-to-English category mapping |

### 2.2 Entity-Relationship & Fan-Out Diagram

```mermaid
erDiagram
    olist_customers_dataset ||--|| olist_orders_dataset : "customer_id (1:1)"
    olist_orders_dataset ||--o{ olist_order_items_dataset : "order_id (1:N, max 21)"
    olist_orders_dataset ||--o{ olist_order_payments_dataset : "order_id (1:N, max 29)"
    olist_orders_dataset ||--o{ olist_order_reviews_dataset : "order_id (1:N, max 3)"
    olist_products_dataset ||--o{ olist_order_items_dataset : "product_id (1:N)"
    olist_sellers_dataset ||--o{ olist_order_items_dataset : "seller_id (1:N)"
    product_category_name_translation |o--o{ olist_products_dataset : "product_category_name (incomplete)"
    olist_geolocation_dataset }o--o{ olist_customers_dataset : "zip_code_prefix (M:N fan-out)"
    olist_geolocation_dataset }o--o{ olist_sellers_dataset : "zip_code_prefix (M:N fan-out)"
```

### 2.3 Column-Level Schema, Data Types & Missingness

#### `olist_orders_dataset.csv` (99,441 rows, 8 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `order_id` | `string` | 0 | 0.00% | 99,441 | **PK candidate** |
| `customer_id` | `string` | 0 | 0.00% | 99,441 | **Unique FK (1:1 with `customers.customer_id`)** |
| `order_status` | `string` | 0 | 0.00% | 8 | Enumerated lifecycle status |
| `order_purchase_timestamp` | `timestamp` | 0 | 0.00% | 98,875 | Range: `2016-09-04 21:15:19` to `2018-10-17 17:30:18` |
| `order_approved_at` | `timestamp` | 160 | 0.16% | 90,733 | Range: `2016-09-15 12:16:38` to `2018-09-03 17:40:06` |
| `order_delivered_carrier_date` | `timestamp` | 1,783 | 1.79% | 81,018 | Range: `2016-10-08 10:34:01` to `2018-09-11 19:48:28` |
| `order_delivered_customer_date` | `timestamp` | 2,965 | 2.98% | 95,664 | Range: `2016-10-11 13:46:32` to `2018-10-17 13:22:46` |
| `order_estimated_delivery_date` | `timestamp` | 0 | 0.00% | 459 | Range: `2016-09-30 00:00:00` to `2018-11-12 00:00:00` |

#### `olist_customers_dataset.csv` (99,441 rows, 5 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `customer_id` | `string` | 0 | 0.00% | 99,441 | **PK candidate** (order-specific surrogate key) |
| `customer_unique_id` | `string` | 0 | 0.00% | 96,096 | True customer identifier across orders |
| `customer_zip_code_prefix` | `string (zero-padded code)` | 0 | 0.00% | 14,994 | Must preserve leading zeros as text |
| `customer_city` | `string` | 0 | 0.00% | 4,119 | Lowercase city names |
| `customer_state` | `string` | 0 | 0.00% | 27 | 2-letter state codes |

#### `olist_order_items_dataset.csv` (112,650 rows, 7 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `order_id` | `string` | 0 | 0.00% | 98,666 | FK to `orders` (part 1 of composite PK) |
| `order_item_id` | `integer` | 0 | 0.00% | 21 | Sequential item index `1..21` per order (part 2 of PK) |
| `product_id` | `string` | 0 | 0.00% | 32,951 | FK to `products` |
| `seller_id` | `string` | 0 | 0.00% | 3,095 | FK to `sellers` |
| `shipping_limit_date` | `timestamp` | 0 | 0.00% | 93,318 | Seller carrier handoff deadline |
| `price` | `float` | 0 | 0.00% | 5,968 | Range: `0.85` to `6,735.00` (mean `120.65`) |
| `freight_value` | `float` | 0 | 0.00% | 6,999 | Range: `0.00` to `409.68` (mean `19.99`; 383 zero-freight items) |

#### `olist_order_payments_dataset.csv` (103,886 rows, 5 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `order_id` | `string` | 0 | 0.00% | 99,440 | FK to `orders` (part 1 of composite PK) |
| `payment_sequential` | `integer` | 0 | 0.00% | 29 | Sequence `1..29` per order (part 2 of PK) |
| `payment_type` | `string` | 0 | 0.00% | 5 | `credit_card`, `boleto`, `voucher`, `debit_card`, `not_defined` |
| `payment_installments` | `integer` | 0 | 0.00% | 24 | Values `0..24` (note: `0` occurs twice) |
| `payment_value` | `float` | 0 | 0.00% | 29,077 | Includes 9 rows with `payment_value <= 0` |

#### `olist_order_reviews_dataset.csv` (99,224 rows, 7 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `review_id` | `string` | 0 | 0.00% | 98,410 | **NOT unique** (789 `review_id`s appear on >1 row) |
| `order_id` | `string` | 0 | 0.00% | 98,673 | **NOT unique** (547 orders have >1 review); composite PK `(review_id, order_id)` |
| `review_score` | `integer` | 0 | 0.00% | 5 | Discrete `1..5` (mean `4.09`) |
| `review_comment_title` | `string` | 87,658 | 88.34% | 4,178 | Mostly sparse |
| `review_comment_message` | `string` | 58,274 | 58.73% | 35,616 | Free-text Portuguese reviews |
| `review_creation_date` | `timestamp` | 0 | 0.00% | 636 | Survey dispatch timestamp |
| `review_answer_timestamp` | `timestamp` | 0 | 0.00% | 98,248 | Customer response timestamp |

#### `olist_products_dataset.csv` (32,951 rows, 9 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `product_id` | `string` | 0 | 0.00% | 32,951 | **PK candidate** |
| `product_category_name` | `string` | 610 | 1.85% | 73 | 610 products have empty category (1,603 order items) |
| `product_name_lenght` | `integer` | 610 | 1.85% | 66 | Source typo (`lenght`) |
| `product_description_lenght` | `integer` | 610 | 1.85% | 2,960 | Source typo (`lenght`) |
| `product_photos_qty` | `integer` | 610 | 1.85% | 19 | Null on exact same 610 rows lacking category |
| `product_weight_g` | `integer` | 2 | 0.01% | 2,204 | 2 missing physical specs |
| `product_length_cm` | `integer` | 2 | 0.01% | 99 | 2 missing physical specs |
| `product_height_cm` | `integer` | 2 | 0.01% | 102 | 2 missing physical specs |
| `product_width_cm` | `integer` | 2 | 0.01% | 95 | 2 missing physical specs |

#### `olist_sellers_dataset.csv` (3,095 rows, 4 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `seller_id` | `string` | 0 | 0.00% | 3,095 | **PK candidate** |
| `seller_zip_code_prefix` | `string (zero-padded code)` | 0 | 0.00% | 2,246 | Must preserve leading zeros as text |
| `seller_city` | `string` | 0 | 0.00% | 611 | Lowercase city names |
| `seller_state` | `string` | 0 | 0.00% | 23 | 2-letter state codes (`SP` = 1,849 / 59.74%) |

#### `olist_geolocation_dataset.csv` (1,000,163 rows, 5 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `geolocation_zip_code_prefix` | `string (zero-padded code)` | 0 | 0.00% | 19,015 | Avg 52.60 rows/zip (max 1,146) |
| `geolocation_lat` | `float` | 0 | 0.00% | >=200,000 | Range: `-36.6054` to `45.0659` (contains outliers) |
| `geolocation_lng` | `float` | 0 | 0.00% | >=200,000 | Range: `-101.4668` to `121.1054` (contains outliers) |
| `geolocation_city` | `string` | 0 | 0.00% | 8,010 | Contains accented/unaccented variants (e.g., `são paulo` vs `sao paulo`) |
| `geolocation_state` | `string` | 0 | 0.00% | 27 | 2-letter state codes |

#### `product_category_name_translation.csv` (71 rows, 2 columns)
| Column | Inferred Type | Null Count | Null % | Distinct Non-Null | Notes |
|---|---|---:|---:|---:|---|
| `product_category_name` | `string` | 0 | 0.00% | 71 | **PK candidate** (missing 2 categories from `products`) |
| `product_category_name_english` | `string` | 0 | 0.00% | 71 | English category label |

---

## 3. Critical Olist Data Nuances & Anomalies

### 3.1 `customer_id` vs. `customer_unique_id` (Identity Split)
- `olist_customers_dataset.csv` has **99,441** distinct `customer_id` values—matching `olist_orders_dataset.csv` 1:1—because Olist generates a fresh `customer_id` token for every checkout.
- `customer_unique_id` has **96,096** distinct values across all orders (**93,358** across `delivered` orders).
- **Impact:** Grouping by `customer_id` falsely yields a 0.00% repeat purchase rate. Using `customer_unique_id` reveals **2,997** repeat customers across all orders (**3.12%**) and **2,801** across delivered orders (**3.00%**), with order counts ranging up to **17 orders** (`{1: 93,099, 2: 2,745, 3: 203, 4: 30, 5: 8, 6: 6, 7: 3, 9: 1, 17: 1}`).

### 3.2 Order Statuses, Null Timestamps & Chronological Anomalies
- **Order Status Distribution (99,441 total):**
  - `delivered`: **96,478** (97.02%)
  - `shipped`: **1,107** (1.11%)
  - `canceled`: **625** (0.63%)
  - `unavailable`: **609** (0.61%)
  - `invoiced`: **314** (0.32%)
  - `processing`: **301** (0.30%)
  - `created`: **5** (0.01%)
  - `approved`: **2** (0.00%)
- **Status-Driven Nulls:**
  - Delivery timestamps are legitimately null for non-delivered statuses (`shipped`: 1,107 null customer delivery; `canceled`: 619 null customer delivery, 550 null carrier, 141 null approval; `unavailable`: 609 null carrier/customer delivery; `invoiced`/`processing`/`created`/`approved`: 100% null carrier/customer delivery).
  - **Edge anomaly in `delivered` orders:** 8 delivered orders are missing `order_delivered_customer_date`, 14 are missing `order_approved_at`, and 2 are missing `order_delivered_carrier_date`.
- **Chronological Inversions:**
  - `order_delivered_carrier_date < order_approved_at`: **1,359** orders
  - `order_delivered_carrier_date < order_purchase_timestamp`: **166** orders
  - `order_delivered_customer_date < order_delivered_carrier_date`: **23** orders
  - `order_approved_at < order_purchase_timestamp`: **0** orders
  - `order_delivered_customer_date < order_purchase_timestamp`: **0** orders
  - `order_estimated_delivery_date < order_purchase_timestamp`: **0** orders
- **Boundary Month Sparseness (Cohort Caution):**
  - `2016-09` to `2016-12` contains only **329** orders (`2016-09`: 4, `2016-10`: 324, `2016-11`: 0, `2016-12`: 1).
  - `2018-09` (`16` orders) and `2018-10` (`4` orders) are partial cutoff months. Cohorts and trend charts should filter or annotate `2017-01` through `2018-08` as the stable full-month window.

### 3.3 Multi-Row Relationships & Fan-Out Prevention
Joining `orders` directly to `order_items`, `order_payments`, `order_reviews`, or `geolocation` without prior aggregation will multiply GMV, payment totals, and order counts:
- **Order Items (`112,650` rows / `98,666` orders):**
  - **9,803** orders (9.94%) have >1 item (up to 21 items); **1,278** orders (1.30%) involve >1 distinct seller.
  - **775** orders in `orders` have **0** rows in `order_items` (`unavailable`: 603, `canceled`: 164, `created`: 5, `invoiced`: 2, `shipped`: 1).
  - Referential integrity: 0 orphan `order_id`, `product_id`, or `seller_id` rows.
- **Order Payments (`103,886` rows / `99,440` orders):**
  - **2,961** orders (2.98%) have >1 payment row (up to 29 rows, e.g., split `credit_card` + `voucher` tenders).
  - **1** delivered order (`bfbd0f9bdef84302105ad712db648a6c`) has **0** payment rows.
  - **2** `credit_card` rows have `payment_installments == 0`.
  - **9** rows have `payment_value <= 0` (6 `voucher`, 3 `not_defined`).
  - **249** orders show `|sum(payment_value) - sum(price + freight_value)| > 1.00` (minor rounding/voucher/interest discrepancies).
- **Order Reviews (`99,224` rows / `98,673` orders):**
  - **789** `review_id` values appear multiple times (same survey linked to multiple orders), and **547** orders have >1 review; **768** orders have no review.
- **Geolocation (`1,000,163` rows / `19,015` zip prefixes):**
  - Average **52.60** rows per zip prefix (up to **1,146** rows for a single zip prefix).
  - **29** rows fall outside Brazilian geographic bounds (`lat` in `[-35, 7]`, `lng` in `[-75, -32]`, reaching `lat=45.07`, `lng=121.11`).
  - **157 / 14,994** customer zip prefixes and **7 / 2,246** seller zip prefixes have no match in `geolocation`.

### 3.4 Missing Category Translations & Source Naming Quirks
- `olist_products_dataset.csv` contains **73** distinct non-null categories plus **610** products with `NULL` category (affecting **1,603** order items).
- `product_category_name_translation.csv` contains only **71** rows, leaving **2** Portuguese categories untranslated:
  - `pc_gamer` (3 products) → should map to `pc_gamer`
  - `portateis_cozinha_e_preparadores_de_alimentos` (10 products) → should map to `kitchen_portable_appliances` (or `portable_kitchen_and_food_preparers`)
  - Together, these 2 untranslated categories affect **24** order items.
- Column spelling typos in `olist_products_dataset.csv`: `product_name_lenght` and `product_description_lenght` must be standardized to `product_name_length` and `product_description_length` in staging.

---

## 4. Business Context Framing: Nordic E-Commerce & BNPL Platform

To align this portfolio project with **Stockholm fintech and Nordic e-commerce analytics standards** (e.g., Klarna-style checkout financing and merchant fulfillment analytics), the Olist marketplace dataset is framed as a **Nordic multi-merchant e-commerce & Buy Now, Pay Later (BNPL) platform**:

| Raw Olist Signal | Nordic E-Commerce / BNPL Domain Mapping | Observed Baseline Volume |
|---|---|---|
| `credit_card` with `payment_installments > 1` | **BNPL Installment Financing** (Split Pay / Monthly Financing: 2x–24x) | **51,170 orders** (51.46% of paid orders; 66.88% of card orders) |
| `credit_card` with `payment_installments == 1` | **Card Pay Now** (Single-charge upfront card) | Combined with upfront methods below (**48,270 orders**, 48.54%) |
| `boleto` (`installments == 1`) | **30-Day Invoice / Direct Bank Payment** (Upfront single settlement; 19,784 rows, 2,869,361.27 ledger total) | 19.04% of payment rows |
| `debit_card` (`installments == 1`) | **Instant Bank / Debit Pay Now** (1,529 rows, 217,989.79 ledger total) | 1.47% of payment rows |
| `voucher` (`installments == 1`) | **Store Credit / Promotional Voucher** (5,775 rows, 379,436.87 ledger total) | 5.56% of payment rows |
| `not_defined` / `installments == 0` | **Payment Anomaly / Unclassified Tender** (3 `not_defined` rows with 0 value; 2 `credit_card` rows with `installments == 0`) | Exclude or normalize to `1` in staging |
| `price` & `payment_value` | **Platform Transaction Currency** (stored in raw `BRL` units; labeled explicitly in marts/BI) | `13,591,643.70` item GMV; `2,251,909.54` freight |

> [!NOTE]
> **Observed BNPL Basket Lift:** Across the 99,440 orders with payment records, orders using BNPL installments (`max(payment_installments) > 1`) have a mean order payment total of **198.68** vs. **121.04** for single-installment/upfront orders — an observed **+64.15% AOV lift** (+77.64 units per order). Zero non-`credit_card` rows carry `payment_installments > 1`.

---

## 5. High-Impact Business Questions & Exact KPI Definitions

### Question 1: BNPL Adoption, AOV Lift & Installment Term Mix
*How widely adopted is installment-based BNPL vs. upfront payment across the platform, and how much incremental Average Order Value (AOV) does BNPL drive?*

- **BNPL Order Adoption Rate (%):**
  $$\text{BNPL Adoption Rate} = \frac{\text{COUNT(DISTINCT order\_id WHERE max\_installments} > 1)}{\text{COUNT(DISTINCT order\_id WITH valid payment)}} \times 100$$
  *(Baseline: `51,170 / 99,440 = 51.46%`)*
- **BNPL Share of Gross Payment Volume (%):**
  $$\text{BNPL GPV Share} = \frac{\sum \text{payment\_value}_{\text{BNPL orders}}}{\sum \text{payment\_value}_{\text{all orders}}} \times 100$$
- **AOV Lift (%):**
  $$\text{AOV Lift} = \left(\frac{\text{AOV}_{\text{BNPL}}}{\text{AOV}_{\text{Upfront}}} - 1\right) \times 100, \quad \text{where } \text{AOV} = \frac{\sum \text{order\_payment\_total}}{\text{COUNT(DISTINCT order\_id)}}$$
  *(Baseline: `(198.68 / 121.04 - 1) × 100 = +64.15%`)*
- **Installment Tier Distribution:** Share of BNPL orders across `2–3x` (Short-Term Pay-in-3), `4–6x` (Mid-Term), `7–12x` (Extended), and `>12x` (Long-Term Financing).

### Question 2: Customer Retention, Repeat Purchase & Cohort Behavior
*What proportion of customers return for a second purchase, and how does retention evolve across monthly acquisition cohorts and initial payment methods (BNPL vs. Upfront)?*

- **Repeat Purchase Rate (%):**
  $$\text{Repeat Purchase Rate} = \frac{\text{COUNT(DISTINCT customer\_unique\_id WHERE delivered\_order\_count} \ge 2)}{\text{COUNT(DISTINCT customer\_unique\_id WHERE delivered\_order\_count} \ge 1)} \times 100$$
  *(Baseline: `2,801 / 93,358 = 3.00%` on delivered orders; `3.12%` across all statuses)*
- **Cohort Month-N Retention Rate (%):**
  $$\text{Retention}_{c, n} = \frac{\text{Active Unique Customers from Cohort } c \text{ in Month } c+n}{\text{Total Unique Customers Acquired in Cohort } c} \times 100$$
- **Customer Lifetime Value (LTV, Realized):**
  $$\text{Realized LTV} = \frac{\sum \text{order\_payment\_total (delivered)}}{\text{COUNT(DISTINCT customer\_unique\_id with delivered orders)}}$$

### Question 3: Delivery SLA Compliance & Customer Satisfaction (CSAT)
*How consistently do deliveries meet the promised `order_estimated_delivery_date` SLA, and what is the review score penalty when deliveries miss SLA?*

- **On-Time Delivery SLA Rate (%):**
  $$\text{SLA Compliance Rate} = \frac{\text{COUNT(delivered orders WHERE delivered\_customer\_date} \le \text{estimated\_delivery\_date)}}{\text{COUNT(delivered orders WITH non-null delivered\_customer\_date)}} \times 100$$
  *(Baseline: `88,644 / 96,470 = 91.89%` on-time; `8.11%` late)*
- **Delivery Delay Days (Variance):**
  $$\text{Delivery Variance (Days)} = \text{DATE\_DIFF}(\text{order\_delivered\_customer\_date}, \text{order\_estimated\_delivery\_date}, \text{DAY})$$
- **Late-Delivery CSAT Penalty:**
  $$\Delta \text{Review Score} = \text{AVG}(\text{review\_score})_{\text{Late}} - \text{AVG}(\text{review\_score})_{\text{On-Time}}$$
  *(Baseline: `2.57 - 4.29 = -1.72` stars on a 5-point scale)*
- **1-Star Detractor Rate (%):** Share of reviewed orders with `review_score == 1` (`11,424 / 99,224 = 11.51%` overall).

### Question 4: Category Revenue, Freight Burden & Product Vertical Performance
*Which product verticals generate the highest Gross Merchandise Value (GMV) and order volume, and where does shipping freight erode unit economics?*

- **Category GMV:** $\sum \text{price}$ across delivered/valid order items (overall item GMV: `13,591,643.70`).
- **Freight-to-Price Ratio (%):**
  $$\text{Freight-to-Price Ratio} = \frac{\sum \text{freight\_value}}{\sum \text{price}} \times 100$$
  *(Baseline overall: `16.57%`; e.g., `watches_gifts`: `8.34%` vs. `bed_bath_table`: `19.74%`)*
- **Average Item Price & Basket Depth:** $\text{AVG}(\text{price})$ and $\text{Items per Order} = \frac{\text{COUNT(order\_items)}}{\text{COUNT(DISTINCT order\_id)}}$.

### Question 5: Seller Fulfillment Speed & Regional Logistics Bottlenecks
*Which merchants and regional corridors drive fulfillment delays between order approval, carrier handoff, and last-mile delivery?*

- **Seller Fulfillment Time (Hours / Days):**
  $$\text{Seller Handoff Days} = \text{TIMESTAMP\_DIFF}(\text{order\_delivered\_carrier\_date}, \text{order\_approved\_at}, \text{HOUR}) / 24.0$$
  *(Baseline: mean `2.81` days, median `1.82` days; note: exclude or flag the `1,359` rows with negative handoff timestamps)*
- **Seller On-Time Dispatch Rate (%):** Share of order items where `order_delivered_carrier_date <= shipping_limit_date`.
- **Transit Time (Days):** `order_delivered_customer_date - order_delivered_carrier_date` segmented by `seller_state → customer_state` lane (noting `SP` originates `59.74%` of sellers and `41.98%` of customer orders).

---

## 6. Recommended Cleaning & Modeling Rules (For Skill 02 & Skill 03)

1. **Order Grain First:** Build `int_order_payments` (1 row per `order_id`, summing `payment_value`, deriving `max_installments`, `is_bnpl_order`, `primary_payment_type`) and `int_order_items` (1 row per `order_id`, summing `price`, `freight_value`, `item_count`, `distinct_sellers`) **before** joining to `fct_orders` to eliminate multi-row fan-out.
2. **Reviews Deduplication:** Deduplicate `olist_order_reviews_dataset` to 1 row per `order_id` (e.g., latest `review_creation_date` / mean `review_score`) before joining to order-level facts.
3. **Geolocation Aggregation:** Filter coordinates to valid regional bounds (`lat` in `[-35, 7]`, `lng` in `[-75, -32]`) and aggregate to **1 median `(lat, lng)` per `zip_code_prefix`**, preserving zip prefixes as zero-padded `VARCHAR`.
4. **Category & Schema Standardization:** Fix `product_name_lenght` → `product_name_length` and `product_description_lenght` → `product_description_length`; impute the 2 missing English translations (`pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos` → `kitchen_portable_appliances`) and label `NULL` categories as `uncategorized`.
5. **Timestamp & Payment Sanity Flags:** Add boolean data-quality flags (`has_chronological_anomaly`, `is_zero_payment_anomaly`) rather than silently dropping records in staging; filter to `order_status = 'delivered'` and valid non-negative intervals in KPI marts.
6. **Customer Identity:** Always join `customer_unique_id` onto `fct_orders` and `dim_customers` for retention, cohort, and LTV calculations.

---

*End of Discovery Report. Ready for user review before committing and proceeding to Skill 02.*
