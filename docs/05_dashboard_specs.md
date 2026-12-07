# 05 — Executive BI Dashboard Blueprint & Looker Studio Specifications

**Project:** Nordic E-Commerce & BNPL Analytics (`nordic-bnpl-analytics`)  
**BI Target:** Google Looker Studio (Direct PostgreSQL Connector to Neon Serverless)  
**Source Layer:** `marts.vw_bi_executive_bnpl`, `marts.vw_bi_customer_rfm`, `marts.vw_bi_logistics_sla`  
**Input Architecture:** [02_architecture_erd.md](file:///e:/nordic-bnpl-analytics/docs/02_architecture_erd.md)  
**Specification Date:** 2026-12-07

---

## 1. Warehouse BI Views Overview & Verification (Neon PostgreSQL)

Looker Studio performs fastest and avoids M:N join fan-out when connected to flat, pre-joined reporting views rather than joining star-schema tables inside BI blends. All three reporting views sit in the `marts` schema on Neon PostgreSQL, built via dbt ([vw_bi_executive_bnpl.sql](file:///e:/nordic-bnpl-analytics/dbt_project/models/marts/bi_views/vw_bi_executive_bnpl.sql), [vw_bi_customer_rfm.sql](file:///e:/nordic-bnpl-analytics/dbt_project/models/marts/bi_views/vw_bi_customer_rfm.sql), [vw_bi_logistics_sla.sql](file:///e:/nordic-bnpl-analytics/dbt_project/models/marts/bi_views/vw_bi_logistics_sla.sql)) and validated with **18/18 passing dbt schema tests**.

| Reporting View | Dashboard Page | Grain | Verified Neon Row Count | Key Looker Studio Safeguards |
|---|---|---|---:|---|
| `marts.vw_bi_executive_bnpl` | Page 1: Executive Overview & BNPL Adoption | 1 row per order line item (`order_item_sk`) | **112,650** | Pre-aggregates `fct_payments` to `order_id` before joining; includes `bnpl_order_id` & `upfront_order_id` for exact `COUNT_DISTINCT` order denominators and AOV. |
| `marts.vw_bi_customer_rfm` | Page 2: Customer Retention & RFM Segmentation | 1 row per persistent customer (`customer_unique_id`) | **96,096** | Exposes pre-computed RFM quintiles, `rfm_segment_sort_order`, `customer_lat_lng` for Geo Maps, and `repeat_customer_id` / `bnpl_customer_id` helpers. |
| `marts.vw_bi_logistics_sla` | Page 3: Logistics SLA & Customer Satisfaction | 1 row per order line item (`order_item_sk`) | **112,650** | Joins `dim_sellers`, `dim_customers`, `dim_products`, and `dim_date`; includes `shipping_route`, `sla_variance_bucket`, `sla_bucket_sort_order`, and distinct SLA order IDs. |

> [!IMPORTANT]
> **Currency & Multi-Item Guardrail:** Monetary figures in the source Olist dataset are denominated in raw **BRL (R$)** (no synthetic FX conversion applied). Because `vw_bi_executive_bnpl` and `vw_bi_logistics_sla` are at line-item grain, always use `COUNT_DISTINCT(order_id)` for order counts and `SUM(item_total_value)` for GMV—never sum `order_payment_total` across line items.

---

## 2. Looker Studio Connection & Data Source Setup

Before building the 3 pages, connect Looker Studio to Neon PostgreSQL using the native **PostgreSQL** connector:

1. **Create Report & Add Data Sources:**
   - Open [Looker Studio](https://lookerstudio.google.com/) → **Create** → **Report** → select the **PostgreSQL** connector.
   - Enter your Neon connection details from `.env` (`PGHOST`, Port `5432`, Database `neondb`, Username `neondb_owner`, Password).
   - Enable **SSL** (Neon requires `sslmode=require`; if prompted for a client cert, leave client cert blank and enable server SSL verification).
2. **Register 3 Separate Data Sources (One per View):**
   - Data Source A: Custom Query or Table `marts.vw_bi_executive_bnpl` → name it **`DS1 - Executive BNPL`**.
   - Data Source B: Custom Query or Table `marts.vw_bi_customer_rfm` → name it **`DS2 - Customer RFM`**.
   - Data Source C: Custom Query or Table `marts.vw_bi_logistics_sla` → name it **`DS3 - Logistics SLA`**.
3. **Configure Field Types in Looker Studio:**
   - In **`DS1`** and **`DS3`**: Verify `purchase_date` and `purchase_month_start` are typed as **Date (`YYYY-MM-DD`)**; set `item_price`, `freight_value`, `item_total_value`, `bnpl_item_total_value`, `upfront_item_total_value` to **Currency (BRL)** or **Number (2 decimals)**.
   - In **`DS2`**: Set `customer_lat_lng` Data Type to **Geo → Latitude, Longitude** (enables native Google Maps Bubble/Heatmap visualizations); set `cohort_month`, `first_order_date`, and `last_order_date` to **Date (`YYYY-MM-DD`)**; set `lifetime_spend`, `repeat_lifetime_spend`, `one_time_lifetime_spend` to **Currency (BRL)**.
4. **Global Page-Level / Report-Level Filter Defaults:**
   - Add a **Date Range Control** on Pages 1 and 3 bound to `purchase_date` (default: `2017-01-01` to `2018-08-31`, or apply a default filter `is_full_dataset_month = TRUE` on trend charts to exclude sparse boundary months `2016-09..12` and `2018-09..10`).
   - Add an **`order_status`** dropdown control on Pages 1 and 3 (default: all orders or `delivered` depending on executive vs. fulfilled view).

---

## 3. Nordic Fintech UI/UX Design & Color Palette

Designed to Nordic fintech executive BI standards (high-contrast whitespace, restrained typography, semantic alert hierarchy, zero chart junk):

### 3.1 Color Palette Specification

| Role | Color Name | Hex Code | Usage Guidelines |
|---|---|---|---|
| **Primary Brand** | Nordic Midnight Navy | `#0F172A` | Header banner, primary typography, primary trend bars/lines, total GMV & customer totals |
| **Secondary Brand** | Arctic Slate Blue | `#2563EB` | Upfront / non-BNPL comparison series, secondary KPI accents, active filter badges |
| **BNPL Highlight** | Nordic Mint Teal | `#0D9488` | All **BNPL Installments** series, BNPL adoption share line, BNPL uplift callouts |
| **BNPL Soft Accent** | Glacier Teal | `#99F6E4` | Stacked fills, subtle BNPL table row highlights, secondary installment tiers |
| **SLA On-Time / Positive** | Boreal Emerald | `#16A34A` | On-time deliveries, Champions / Loyal segments, 4–5★ review indicators |
| **SLA Warning** | Nordic Amber | `#D97706` | Moderate delay (`Late 1-3 days`), `At Risk` RFM segment, watch-list routes |
| **SLA Breach Alert** | Crimson Coral | `#DC2626` | SLA breaches (`Late 4+ days`), `1-star review rate`, `Severely Late` highlights |
| **Neutral / Muted** | Cool Slate | `#64748B` | Axis labels, gridlines (`#E2E8F0`), `One-Time Buyer` & `Hibernating` series |
| **Canvas / Card Surface** | Frost White / Snow | `#F8FAFC` / `#FFFFFF` | Page background `#F8FAFC`; card containers `#FFFFFF` with `1px solid #E2E8F0` border & `8px` radius |

### 3.2 Typography & Layout Standards
- **Font Family:** `Inter` or `Roboto` (Looker Studio native).
- **Canvas Size:** `16:9` Widescreen (`1440 × 900 px` per page), `16 px` outer margins, `12 px` gutter between cards.
- **Header Bar (`72 px` height):** `#0F172A` background, `#FFFFFF` page title (`20 px` Bold), subtitle (`12 px` `#94A3B8`), and right-aligned global filter controls (`Date Range`, `Order Status` / `Region`).
- **KPI Scorecard Strip (`100 px` height):** 4–5 equal-width cards across the top, compact number formatting (`R$ 15.84M`, `51.53%`), and subtle bottom accent bar (`3 px`) matching semantic role.

---

## 4. Page 1: Executive Overview & BNPL Adoption

**Primary Data Source:** `marts.vw_bi_executive_bnpl` (`DS1 - Executive BNPL`)  
**Business Goal:** Quantify overall marketplace scale, prove the **BNPL AOV uplift (+64.4% higher ticket size for BNPL vs. Upfront)**, track monthly BNPL penetration, and identify top revenue-driving product categories.

### 4.1 Page 1 ASCII Wireframe

```text
+---------------------------------------------------------------------------------------------------+
| [NAVY #0F172A]  NORDIC BNPL ANALYTICS  |  Page 1: Executive Overview & BNPL Adoption              |
|                 Filters: [ Date: 2017-01-01 - 2018-08-31 v ] [ Order Status v ] [ Payment Model v]|
+---------------------------------------------------------------------------------------------------+
| +-----------------+ +-----------------+ +-----------------+ +-----------------+ +---------------+ |
| | KPI 1.1         | | KPI 1.2         | | KPI 1.3         | | KPI 1.4         | | KPI 1.5       | |
| | Total GMV       | | Total Orders    | | BNPL Share (GMV)| | BNPL AOV        | | Upfront AOV   | |
| | R$ 15.84M       | | 98,666          | | 63.61%          | | R$ 198.22       | | R$ 120.56     | |
| +-----------------+ +-----------------+ +-----------------+ +-----------------+ +---------------+ |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------------------+ +-------------------------------------+ |
| | CHART 1.1: Monthly GMV & BNPL GMV Share Trend         | | CHART 1.2: Installment Tier Mix     | |
| | (Combo Chart: Stacked Bars + % Line)                  | | (Horizontal / Vertical Bar Chart)   | |
| |                                                       | |                                     | |
| |   [Bars: BNPL GMV (#0D9488) + Upfront (#2563EB)]      | |  Upfront (1x)     |██████  5.77M    | |
| |   [Line: BNPL Share % (#0F172A) on Right Y-Axis]      | |  Short (2-3x)     |███     3.08M    | |
| |                                                       | |  Mid (4-6x)       |███     2.94M    | |
| |   2017-01 --------> 2018-08                           | |  Extended (7-12x) |████    3.98M    | |
| |                                                       | |  Long (>12x)      |        0.08M    | |
| +-------------------------------------------------------+ +-------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------------------+ +-------------------------------------+ |
| | CHART 1.3: Top 10 Product Categories by GMV           | | CHART 1.4: Payment Method Breakdown | |
| | (Stacked Horizontal Bar: BNPL vs. Upfront GMV)        | | (Donut Chart + Summary Table)       | |
| |                                                       | |                                     | |
| |  health_beauty          |████████████|████  R$1.44M   | |  BNPL Installments     63.61% GMV   | |
| |  watches_gifts          |█████████████|██   R$1.31M   | |  Card Pay Now          14.8%  GMV   | |
| |  bed_bath_table         |███████████|███    R$1.24M   | |  30-Day Invoice/Boleto 17.6%  GMV   | |
| |  ...                    |                   ...       | |  Instant Debit / Vouch  4.0%  GMV   | |
| +-------------------------------------------------------+ +-------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
```

### 4.2 Page 1 Chart & Calculated Field Specifications

#### KPI Scorecards (Row 1)

| ID | Card Title | Data Source View | Chart Type | Metric Formula (Looker Studio) | Verified Baseline (All Orders) | Style / Accent |
|---|---|---|---|---|---:|---|
| **KPI 1.1** | Total GMV (Item + Freight) | `vw_bi_executive_bnpl` | Scorecard | `SUM(item_total_value)` | `R$ 15,843,553.24` | Bottom bar `#0F172A` |
| **KPI 1.2** | Total Orders | `vw_bi_executive_bnpl` | Scorecard | `COUNT_DISTINCT(order_id)` | `98,666` | Bottom bar `#0F172A` |
| **KPI 1.3** | BNPL GMV Share (%) | `vw_bi_executive_bnpl` | Scorecard | **Calc Field `BNPL GMV Share %`:** `SUM(bnpl_item_total_value) / SUM(item_total_value)` | `63.61%` | Bottom bar `#0D9488` |
| **KPI 1.4** | BNPL Order AOV | `vw_bi_executive_bnpl` | Scorecard | **Calc Field `BNPL AOV`:** `SUM(bnpl_item_total_value) / COUNT_DISTINCT(bnpl_order_id)` | `R$ 198.22` | Bottom bar `#0D9488` |
| **KPI 1.5** | Upfront Order AOV | `vw_bi_executive_bnpl` | Scorecard | **Calc Field `Upfront AOV`:** `SUM(upfront_item_total_value) / COUNT_DISTINCT(upfront_order_id)` | `R$ 120.56` | Bottom bar `#2563EB` |

#### Charts (Rows 2 & 3)

1. **Chart 1.1 — Monthly GMV & BNPL Share Trend**
   - **Data Source View:** `marts.vw_bi_executive_bnpl`
   - **Chart Type:** Combo Chart (Stacked Bars + Line on Secondary Y-Axis)
   - **Filter:** `is_full_dataset_month = TRUE` (covers stable `2017-01` to `2018-08` window)
   - **Dimension (X-axis):** `purchase_month_start` (Granularity: Year Month `YYYY-MM`, Sort Ascending)
   - **Metrics (Y-axis):**
     - Left Y-Axis (Stacked Bars): `SUM(bnpl_item_total_value)` (Label: `BNPL GMV`, `#0D9488`) and `SUM(upfront_item_total_value)` (Label: `Upfront GMV`, `#2563EB`)
     - Right Y-Axis (Line): `BNPL GMV Share %` (`#0F172A`, `2.5px` stroke with data points)
   - **Looker Studio Calculated Field Formulas:**
     - `BNPL GMV Share %` = `SUM(bnpl_item_total_value) / SUM(item_total_value)` (Format: Percent `0.0%`)

2. **Chart 1.2 — Installment Tier Distribution & AOV**
   - **Data Source View:** `marts.vw_bi_executive_bnpl`
   - **Chart Type:** Combo Bar + Line Chart (or Dual-Metric Bar Chart)
   - **Dimension (X-axis):** `installment_tier` (Sort by `MIN(installment_tier_sort_order)` Ascending so order is `Upfront (1x)` → `Short-Term (2-3x)` → `Mid-Term (4-6x)` → `Extended (7-12x)` → `Long-Term (>12x)`)
   - **Metrics (Y-axis):**
     - Left Y-Axis (Bars, `#0D9488`): `SUM(item_total_value)` (Total GMV)
     - Right Y-Axis (Line/Dots, `#0F172A`): `Overall AOV`
   - **Looker Studio Calculated Field Formulas:**
     - `Overall AOV` = `SUM(item_total_value) / COUNT_DISTINCT(order_id)` (Format: Currency `R$ #,##0.00`)
     - *Expected insight:* AOV scales monotonically from `R$ 120.56` (`1x`) to `R$ 334.41` (`7-12x`) and `R$ 416.01` (`>12x`).

3. **Chart 1.3 — Top 10 Product Categories by GMV (BNPL vs. Upfront)**
   - **Data Source View:** `marts.vw_bi_executive_bnpl`
   - **Chart Type:** Stacked Horizontal Bar Chart (Top 10 by `SUM(item_total_value)`)
   - **Dimension (Y-axis / Category):** `product_category_name_en` (Sort Descending by `SUM(item_total_value)`)
   - **Breakdown Dimension:** `payment_model` (`BNPL Installments` = `#0D9488`, `Upfront / Non-BNPL` = `#2563EB`)
   - **Metric (X-axis):** `SUM(item_total_value)`
   - **Looker Studio Calculated Field Formulas:**
     - Optional tooltip metric `BNPL Order Share %` = `COUNT_DISTINCT(bnpl_order_id) / COUNT_DISTINCT(order_id)` (Shows high BNPL concentration in `watches_gifts` at `75.58%` GMV share and `bed_bath_table` at `68.58%`).

4. **Chart 1.4 — Nordic Payment Method Mix**
   - **Data Source View:** `marts.vw_bi_executive_bnpl`
   - **Chart Type:** Donut Chart (`55%` inner hole)
   - **Dimension (Slice):** `nordic_payment_method`
   - **Metric (Value):** `SUM(item_total_value)`
   - **Looker Studio Calculated Field Formulas:**
     - `Order Count` = `COUNT_DISTINCT(order_id)` (available as tooltip / companion table column)
     - `Method AOV` = `SUM(item_total_value) / COUNT_DISTINCT(order_id)`

---

## 5. Page 2: Customer Retention & RFM Segmentation

**Primary Data Source:** `marts.vw_bi_customer_rfm` (`DS2 - Customer RFM`)  
**Business Goal:** Surface the critical retention bottleneck (**97.09% one-time buyers / 2.91% repeat rate**), quantify the value of `Champions` and `Potential Loyalists` vs. `At Risk` customers, and map regional customer concentration across Brazil.

### 5.1 Page 2 ASCII Wireframe

```text
+---------------------------------------------------------------------------------------------------+
| [NAVY #0F172A]  NORDIC BNPL ANALYTICS  |  Page 2: Customer Retention & RFM Segmentation           |
|                 Filters: [ Cohort Month v ] [ Customer Region v ] [ RFM Segment v ] [ BNPL User v]|
+---------------------------------------------------------------------------------------------------+
| +--------------------+ +--------------------+ +--------------------+ +--------------------------+ |
| | KPI 2.1            | | KPI 2.2            | | KPI 2.3            | | KPI 2.4                  | |
| | Unique Customers   | | Repeat Buyer Rate  | | Avg Customer LTV   | | BNPL Customer Adoption   | |
| | 96,096             | | 2.91% (2,801)      | | R$ 166.59          | | 51.64% (49,627 users)    | |
| +--------------------+ +--------------------+ +--------------------+ +--------------------------+ |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------------------+ +-------------------------------------+ |
| | CHART 2.1: RFM Segment Breakdown (Customers & LTV)    | | CHART 2.2: Repeat vs. One-Time      | |
| | (Combo Horizontal Bar: Customer Count & Avg LTV)      | | Buyer Revenue & LTV Comparison      | |
| |                                                       | | (Stacked Bar / Side-by-Side Column) | |
| |  Champions (#16A34A)          | 1,063  | Avg R$382.54 | |                                     | |
| |  Loyal Customers (#0D9488)    |   877  | Avg R$250.93 | |  One-Time (1):  R$ 15.14M (94.6%)   | |
| |  Potential Loyalists (#2563EB)|14,753  | Avg R$305.22 | |  Repeat (2+):   R$  0.87M ( 5.4%)   | |
| |  New Customers (#38BDF8)      |22,382  | Avg R$ 73.17 | |                                     | |
| |  At Risk (#D97706)            |30,061  | Avg R$188.11 | |  Avg LTV: Repeat R$309.68 vs        | |
| |  Hibernating (#64748B)        |26,960  | Avg R$133.04 | |           One-Time R$162.30 (+90.8%)| |
| +-------------------------------------------------------+ +-------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------------------+ +-------------------------------------+ |
| | CHART 2.3: Regional Customer Concentration Map        | | CHART 2.4: Regional Volume & Spend  | |
| | (Google Maps Bubble Map using customer_lat_lng)       | | (Bar Chart by Customer Region)      | |
| |                                                       | |                                     | |
| |        [ Brazil Geo Bubble Map ]                      | |  Southeast    |████████████ 65,893  | |
| |        Bubble Size = Customers                        | |  South        |███          13,686  | |
| |        Bubble Color = Avg LTV (BRL)                   | |  Northeast    |██            9,133  | |
| |        (Heavy density in SP/RJ/MG/PR/RS)              | |  Central-West |█             5,590  | |
| |                                                       | |  North        |              1,794  | |
| +-------------------------------------------------------+ +-------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
```

### 5.2 Page 2 Chart & Calculated Field Specifications

#### KPI Scorecards (Row 1)

| ID | Card Title | Data Source View | Chart Type | Metric Formula (Looker Studio) | Verified Baseline | Style / Accent |
|---|---|---|---|---|---:|---|
| **KPI 2.1** | Total Unique Customers | `vw_bi_customer_rfm` | Scorecard | `COUNT_DISTINCT(customer_unique_id)` | `96,096` | Bottom bar `#0F172A` |
| **KPI 2.2** | Repeat Buyer Rate (%) | `vw_bi_customer_rfm` | Scorecard | **Calc Field `Repeat Buyer Rate %`:** `COUNT_DISTINCT(repeat_customer_id) / COUNT_DISTINCT(customer_unique_id)` | `2.91%` | Bottom bar `#D97706` |
| **KPI 2.3** | Avg Customer LTV | `vw_bi_customer_rfm` | Scorecard | **Calc Field `Avg LTV`:** `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)` | `R$ 166.59` | Bottom bar `#2563EB` |
| **KPI 2.4** | BNPL Customer Share (%) | `vw_bi_customer_rfm` | Scorecard | **Calc Field `BNPL Customer Share %`:** `COUNT_DISTINCT(bnpl_customer_id) / COUNT_DISTINCT(customer_unique_id)` | `51.64%` | Bottom bar `#0D9488` |

#### Charts (Rows 2 & 3)

1. **Chart 2.1 — RFM Segment Breakdown (Volume vs. Avg LTV)**
   - **Data Source View:** `marts.vw_bi_customer_rfm`
   - **Chart Type:** Table with Embedded Bars & Heatmap (or Combo Bar Chart)
   - **Dimension (Rows / X-axis):** `rfm_segment` (Sort by `MIN(rfm_segment_sort_order)` Ascending: `Champions` → `Loyal Customers` → `Potential Loyalists` → `New Customers` → `At Risk` → `Hibernating`)
   - **Metrics (Columns / Y-axis):**
     - `Customer Count` = `COUNT_DISTINCT(customer_unique_id)` (Bar color `#0F172A`)
     - `Customer Share %` = `COUNT_DISTINCT(customer_unique_id)` displayed as `% of total`
     - `Total Spend (BRL)` = `SUM(lifetime_spend)`
     - `Avg LTV (BRL)` = `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)` (Heatmap `#0D9488`)
     - `BNPL Adoption %` = `COUNT_DISTINCT(bnpl_customer_id) / COUNT_DISTINCT(customer_unique_id)`
   - **Looker Studio Calculated Field Formulas:**
     - `Avg LTV (BRL)` = `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)`
     - `BNPL Adoption %` = `COUNT_DISTINCT(bnpl_customer_id) / COUNT_DISTINCT(customer_unique_id)`

2. **Chart 2.2 — Repeat vs. One-Time Buyer Revenue & LTV**
   - **Data Source View:** `marts.vw_bi_customer_rfm`
   - **Chart Type:** 100% Stacked Bar Chart paired with a Comparison Scorecard / Column Chart
   - **Dimension (X-axis):** `buyer_type` (`Repeat Buyer (2+)` = `#0D9488`, `One-Time Buyer (1)` = `#64748B`)
   - **Metrics (Y-axis):**
     - Primary Metric: `SUM(lifetime_spend)` (Total Revenue Contribution: `R$ 15.14M` One-Time vs. `R$ 0.87M` Repeat)
     - Secondary Metric: `Avg LTV (BRL)` = `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)`
   - **Looker Studio Calculated Field Formulas:**
     - `Repeat Revenue Share %` = `SUM(repeat_lifetime_spend) / SUM(lifetime_spend)` (`5.42%`)
     - `Repeat Avg LTV` = `SUM(repeat_lifetime_spend) / COUNT_DISTINCT(repeat_customer_id)` (`R$ 309.68`)

3. **Chart 2.3 — Regional Customer Concentration Geo Map**
   - **Data Source View:** `marts.vw_bi_customer_rfm`
   - **Chart Type:** Google Maps Bubble Map
   - **Filter:** `customer_lat_lng IS NOT NULL` (excludes the 157 unmatched postal prefixes cleanly)
   - **Geo Dimension:** `customer_lat_lng` (Typed as `Latitude, Longitude` in Looker Studio; Zoom Area: Brazil)
   - **Tooltip Dimension:** `customer_city` / `customer_state`
   - **Bubble Size Metric:** `COUNT_DISTINCT(customer_unique_id)`
   - **Bubble Color Metric:** `Avg LTV (BRL)` (`SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)`) — gradient from `#99F6E4` to `#0F172A`
   - **Looker Studio Calculated Field Formulas:**
     - `Avg LTV (BRL)` = `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)`

4. **Chart 2.4 — Customer Count & Spend by Macro Region**
   - **Data Source View:** `marts.vw_bi_customer_rfm`
   - **Chart Type:** Dual-Axis Bar Chart (or Horizontal Bar Chart)
   - **Dimension (X-axis / Category):** `customer_region` (Sort Descending by `COUNT_DISTINCT(customer_unique_id)`: `Southeast`, `South`, `Northeast`, `Central-West`, `North`)
   - **Metrics (Y-axis):**
     - Bar 1 (`#0F172A`): `COUNT_DISTINCT(customer_unique_id)`
     - Bar 2 (`#0D9488`): `SUM(lifetime_spend)`
   - **Looker Studio Calculated Field Formulas:**
     - `Regional Spend Share %` = `SUM(lifetime_spend)` displayed as `% of total` (`Southeast` = `64.61%` of spend, `68.57%` of customers).

---

## 6. Page 3: Logistics SLA & Customer Satisfaction

**Primary Data Source:** `marts.vw_bi_logistics_sla` (`DS3 - Logistics SLA`)  
**Business Goal:** Monitor delivery SLA compliance (**91.89% On-Time vs. 8.11% Late**), prove the steep satisfaction cliff when `sla_variance_days` crosses `0` (dropping from **4.14★** to **1.69★** and spiking 1-star reviews to **69.03%**), and pinpoint the worst-performing shipping routes and product categories.

### 6.1 Page 3 ASCII Wireframe

```text
+---------------------------------------------------------------------------------------------------+
| [NAVY #0F172A]  NORDIC BNPL ANALYTICS  |  Page 3: Logistics SLA & Customer Satisfaction           |
|                 Filters: [ Date: 2017-01-01 - 2018-08-31 v ] [ Seller Region v ] [ Category v ]   |
+---------------------------------------------------------------------------------------------------+
| +-----------------+ +-----------------+ +-----------------+ +-----------------+ +---------------+ |
| | KPI 3.1         | | KPI 3.2         | | KPI 3.3         | | KPI 3.4         | | KPI 3.5       | |
| | On-Time Rate    | | SLA Breach Rate | | Avg Delivery    | | Avg Review Score| | 1-Star Rate   | |
| | 91.89%          | | 8.11% (7,827)   | | 12.47 Days      | | 4.03 / 5.00     | | 10.92%        | |
| +-----------------+ +-----------------+ +-----------------+ +-----------------+ +---------------+ |
+---------------------------------------------------------------------------------------------------+
| +------------------------------------+ +--------------------------------------------------------+ |
| | CHART 3.1: Delivery SLA Status     | | CHART 3.2: SLA Variance vs. Review Score & 1-Star Rate | |
| | (Donut Chart)                      | | (Combo Bar + Line Chart across SLA Variance Buckets)   | |
| |                                    | |                                                        | |
| |   On-Time (#16A34A)       91.89%   | |  4.2★ |███ ███ ███ ███                                | |
| |   Late Breach (#DC2626)    8.11%   | |  3.0★ |                ███                             | |
| |   (Delivered Orders = 96,476)      | |  1.7★ |                    ███ ███ ███  [69% 1-star!]  | |
| |                                    | |       Early15+ Early8-14 Early1-7 0d  L1-3 L4-7 L8-14  | |
| +------------------------------------+ +--------------------------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------------------+ +-------------------------------------+ |
| | CHART 3.3: Worst-Performing Shipping Routes           | | CHART 3.4: Worst Categories by SLA  | |
| | (Table w/ Heatmaps — Min 500 Delivered Orders)        | | Breach Rate & 1-Star Review Rate    | |
| |                                                       | | (Horizontal Bar / Scatter Plot)     | |
| |  Route     | Delivered | Late %   | Avg ★ | Handoff   | |                                     | |
| |  SP -> RJ  |     8,188 | 15.44%   |  3.79 | 2.8d      | |  X: Late Delivery Rate (%)          | |
| |  SP -> CE  |       970 | 15.26%   |  3.88 | 2.6d      | |  Y: Avg Review Score (1.0 - 5.0)    | |
| |  SP -> BA  |     2,312 | 14.92%   |  3.80 | 2.7d      | |  Bubble Size: Delivered Orders      | |
| |  SP -> ES  |     1,467 | 14.11%   |  3.98 | 2.5d      | |  Highlight: Categories > 10% Late   | |
| +-------------------------------------------------------+ +-------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
```

### 6.2 Page 3 Chart & Calculated Field Specifications

#### KPI Scorecards (Row 1)

| ID | Card Title | Data Source View | Chart Type | Metric Formula (Looker Studio) | Verified Baseline | Style / Accent |
|---|---|---|---|---|---:|---|
| **KPI 3.1** | On-Time Delivery Rate (%) | `vw_bi_logistics_sla` | Scorecard | **Calc Field `On-Time Rate %`:** `COUNT_DISTINCT(on_time_order_id) / COUNT_DISTINCT(delivered_order_id)` | `91.89%` | Bottom bar `#16A34A` |
| **KPI 3.2** | Late SLA Breach Rate (%) | `vw_bi_logistics_sla` | Scorecard | **Calc Field `SLA Breach Rate %`:** `COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)` | `8.11%` | Bottom bar `#DC2626` |
| **KPI 3.3** | Avg End-to-End Delivery | `vw_bi_logistics_sla` | Scorecard | `AVG(total_delivery_days)` (Format: `0.00 "days"`) | `12.47 days` | Bottom bar `#0F172A` |
| **KPI 3.4** | Avg Review Score | `vw_bi_logistics_sla` | Scorecard | `AVG(review_score)` (Format: `0.00`) | `4.03` | Bottom bar `#2563EB` |
| **KPI 3.5** | 1-Star Order Rate (%) | `vw_bi_logistics_sla` | Scorecard | **Calc Field `1-Star Order Rate %`:** `COUNT_DISTINCT(one_star_order_id) / COUNT_DISTINCT(order_id)` | `10.92%` (`10,778 / 98,666`) | Bottom bar `#DC2626` |

#### Charts (Rows 2 & 3)

1. **Chart 3.1 — On-Time vs. Late Delivery Rate**
   - **Data Source View:** `marts.vw_bi_logistics_sla`
   - **Chart Type:** Donut Chart (`55%` inner hole)
   - **Filter:** `delivery_sla_status != 'In Transit / Undelivered'` (isolates the `96,476` delivered orders with known SLA outcomes)
   - **Dimension (Slice):** `delivery_sla_status` (`On-Time` = `#16A34A`, `Late (SLA Breach)` = `#DC2626`)
   - **Metric (Value):** `COUNT_DISTINCT(delivered_order_id)`

2. **Chart 3.2 — SLA Variance vs. Review Score & 1-Star Rate Correlation**
   - **Data Source View:** `marts.vw_bi_logistics_sla`
   - **Chart Type:** Combo Bar + Line Chart (Bars for Avg Review Score, Line on Right Y-Axis for 1-Star Rate %; *alternative optional view:* Scatter Plot with `AVG(sla_variance_days)` on X-axis and `AVG(review_score)` on Y-axis per `product_category_name_en`)
   - **Filter:** `sla_variance_bucket != 'Undelivered'` (or keep `Undelivered` as the rightmost comparison bucket)
   - **Dimension (X-axis):** `sla_variance_bucket` (Sort by `MIN(sla_bucket_sort_order)` Ascending: `Early (15+ days)` → `Early (8-14 days)` → `Early (1-7 days)` → `On Time (0 days)` → `Late (1-3 days)` → `Late (4-7 days)` → `Late (8-14 days)` → `Severely Late (15+ days)`)
   - **Metrics (Y-axis):**
     - Left Y-Axis (Bars, `#2563EB`): `AVG(review_score)` (Scale fixed `1.0` to `5.0`)
     - Right Y-Axis (Line, `#DC2626`): `1-Star Order Rate %`
   - **Looker Studio Calculated Field Formulas:**
     - `1-Star Order Rate %` = `COUNT_DISTINCT(one_star_order_id) / COUNT_DISTINCT(order_id)` (Format: Percent `0.0%`)
     - *Expected insight:* Sharp structural break at `0` days—`Late (8-14 days)` drops to `1.69★` with `69.03%` 1-star reviews vs. `4.24★` (`6.33%` 1-star) for `Early (8-14 days)`.

3. **Chart 3.3 — Worst-Performing Shipping Routes (`Origin State -> Destination State`)**
   - **Data Source View:** `marts.vw_bi_logistics_sla`
   - **Chart Type:** Paginated Table with Conditional Formatting & Heatmaps
   - **Filter:** `delivered_order_id IS NOT NULL` + Metric Filter `Delivered Orders >= 500` (prevents tiny routes with 1–2 orders from skewing top-10 late rates)
   - **Dimension (Rows):** `shipping_route` (Sort Descending by `SLA Breach Rate %`)
   - **Metrics (Columns):**
     - `Delivered Orders` = `COUNT_DISTINCT(delivered_order_id)`
     - `SLA Breach Rate %` = `COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)` (Heatmap `#DC2626`)
     - `Late Dispatch Rate %` = `COUNT_DISTINCT(late_dispatch_order_id) / COUNT_DISTINCT(delivered_order_id)`
     - `Avg Transit Days` = `AVG(transit_days)`
     - `Avg Review Score` = `AVG(review_score)`
   - **Looker Studio Calculated Field Formulas:**
     - `SLA Breach Rate %` = `COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)`
     - `Late Dispatch Rate %` = `COUNT_DISTINCT(late_dispatch_order_id) / COUNT_DISTINCT(delivered_order_id)`
     - *Top baseline bottlenecks:* `SP -> RJ` (`15.44%` late across `8,188` orders), `SP -> CE` (`15.26%`), `SP -> BA` (`14.92%`), `SP -> ES` (`14.11%`).

4. **Chart 3.4 — Category Logistics Risk Matrix (SLA Breach Rate vs. Review Score)**
   - **Data Source View:** `marts.vw_bi_logistics_sla`
   - **Chart Type:** Scatter / Bubble Plot
   - **Filter:** `delivered_order_id IS NOT NULL` + Metric Filter `Delivered Orders >= 200`
   - **Dimension (Bubble):** `product_category_name_en`
   - **X-axis Metric:** `SLA Breach Rate %` (`COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)`)
   - **Y-axis Metric:** `AVG(review_score)`
   - **Bubble Size Metric:** `COUNT_DISTINCT(delivered_order_id)`
   - **Color Dimension:** `product_category_name_en` (or threshold-colored via Conditional Formatting: `#DC2626` when `SLA Breach Rate % > 0.10`)
   - **Looker Studio Calculated Field Formulas:**
     - `SLA Breach Rate %` = `COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)`
     - `Avg Handoff Delay (Days)` = `AVG(seller_handoff_days)` (optional tooltip to separate merchant dispatch delays from carrier transit delays)

---

## 7. Complete Looker Studio Calculated Fields Reference

Copy and paste these exact formulas when configuring **Manage Added Data Sources → Edit → Add a Field** in Looker Studio:

| Data Source | Calculated Field Name | Formula | Output Format |
|---|---|---|---|
| `DS1 - Executive BNPL` | `Total Orders` | `COUNT_DISTINCT(order_id)` | Number (`#,##0`) |
| `DS1 - Executive BNPL` | `BNPL Orders` | `COUNT_DISTINCT(bnpl_order_id)` | Number (`#,##0`) |
| `DS1 - Executive BNPL` | `BNPL Order Share %` | `COUNT_DISTINCT(bnpl_order_id) / COUNT_DISTINCT(order_id)` | Percent (`0.00%`) |
| `DS1 - Executive BNPL` | `BNPL GMV Share %` | `SUM(bnpl_item_total_value) / SUM(item_total_value)` | Percent (`0.00%`) |
| `DS1 - Executive BNPL` | `Overall AOV` | `SUM(item_total_value) / COUNT_DISTINCT(order_id)` | Currency (BRL) |
| `DS1 - Executive BNPL` | `BNPL AOV` | `SUM(bnpl_item_total_value) / COUNT_DISTINCT(bnpl_order_id)` | Currency (BRL) |
| `DS1 - Executive BNPL` | `Upfront AOV` | `SUM(upfront_item_total_value) / COUNT_DISTINCT(upfront_order_id)` | Currency (BRL) |
| `DS2 - Customer RFM` | `Total Customers` | `COUNT_DISTINCT(customer_unique_id)` | Number (`#,##0`) |
| `DS2 - Customer RFM` | `Repeat Buyer Rate %` | `COUNT_DISTINCT(repeat_customer_id) / COUNT_DISTINCT(customer_unique_id)` | Percent (`0.00%`) |
| `DS2 - Customer RFM` | `BNPL Customer Share %` | `COUNT_DISTINCT(bnpl_customer_id) / COUNT_DISTINCT(customer_unique_id)` | Percent (`0.00%`) |
| `DS2 - Customer RFM` | `Avg LTV (BRL)` | `SUM(lifetime_spend) / COUNT_DISTINCT(customer_unique_id)` | Currency (BRL) |
| `DS2 - Customer RFM` | `Repeat Revenue Share %` | `SUM(repeat_lifetime_spend) / SUM(lifetime_spend)` | Percent (`0.00%`) |
| `DS3 - Logistics SLA` | `Delivered Orders` | `COUNT_DISTINCT(delivered_order_id)` | Number (`#,##0`) |
| `DS3 - Logistics SLA` | `On-Time Rate %` | `COUNT_DISTINCT(on_time_order_id) / COUNT_DISTINCT(delivered_order_id)` | Percent (`0.00%`) |
| `DS3 - Logistics SLA` | `SLA Breach Rate %` | `COUNT_DISTINCT(late_order_id) / COUNT_DISTINCT(delivered_order_id)` | Percent (`0.00%`) |
| `DS3 - Logistics SLA` | `Late Dispatch Rate %` | `COUNT_DISTINCT(late_dispatch_order_id) / COUNT_DISTINCT(delivered_order_id)` | Percent (`0.00%`) |
| `DS3 - Logistics SLA` | `1-Star Order Rate %` | `COUNT_DISTINCT(one_star_order_id) / COUNT_DISTINCT(order_id)` | Percent (`0.00%`) |

---

*End of BI Dashboard Blueprint. Ready for final user approval before Git commit and push.*
