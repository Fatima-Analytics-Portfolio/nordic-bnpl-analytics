---
name: 01-discovery
description: "Inspect raw Olist CSV datasets, identify data quality anomalies, and frame the business context as a Nordic E-Commerce and BNPL platform."
---

# Skill 01: Data Discovery & Business Framing

**Input:** Raw CSV files located in `data/raw/`
**Output Artifact:** `docs/01_discovery_report.md` (and initial `.gitignore`)

## Instructions:
1. **Environment & Git Hygiene:**
   - Ensure a `.gitignore` file exists in the root directory ignoring `data/raw/`, `.env`, `__pycache__/`, and `.venv/`.
2. **Comprehensive Schema & Data Inspection:**
   - Write and run a lightweight Python inspection script (do not commit temporary scripts unless useful) to inspect all CSV files in `data/raw/`.
   - Document exact row counts, column names, data types, primary key candidates, and missing value percentages for every table.
3. **Critical Olist Data Nuances & Anomalies:**
   - Explicitly verify and document key Olist quirks:
     - Distinguish `customer_id` (per-order key) vs. `customer_unique_id` (true customer identifier needed for retention/cohort analysis).
     - Identify date anomalies (e.g., `order_delivered_customer_date` earlier than `order_purchase_timestamp`, or null delivery dates for canceled orders).
     - Check multi-row relationships (e.g., multiple items per order in `olist_order_items_dataset.csv` and multiple payment rows per order in `olist_order_payments_dataset.csv` to prevent fan-out duplication).
     - Check missing translations in `product_category_name_translation.csv`.
4. **Business Context Framing (Nordic E-Commerce & BNPL):**
   - Frame the dataset as a Nordic E-Commerce & Buy Now, Pay Later (BNPL) platform (inspired by Stockholm fintech standards).
   - Map `payment_installments > 1` and `credit_card` / `voucher` behaviors to BNPL installment adoption vs. upfront payment behavior.
5. **Define 5 High-Impact Business Questions & KPIs:**
   - Formulate 5 concrete business questions and exact KPI formulas covering:
     1. BNPL adoption rate, average order value (AOV) lift for installments vs. upfront, and installment distribution.
     2. Customer retention rate, repeat purchase rate, and cohort behavior (using `customer_unique_id`).
     3. Delivery SLA compliance (`actual vs. estimated delivery`) and its direct correlation with `review_score`.
     4. Category profitability, freight-to-price ratio, and top-performing product verticals.
     5. Seller fulfillment speed and regional logistics bottlenecks.
6. **Generate Report & Stop:**
   - Compile all findings, tables, and cleaning rules into `docs/01_discovery_report.md`.
   - Summarize the findings for the user and **STOP for approval** before proceeding to Skill 02.
   - **Post-Approval Git Action:** Once the user approves (`OK`), run `git status --short` to verify no secrets or raw files are staged, then execute `git add docs/01_discovery_report.md .gitignore .agents/`, `git commit -m "docs(discovery): add Olist data discovery report and business framing"`, and `git push`.
