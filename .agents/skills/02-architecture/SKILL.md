---
name: 02-architecture
description: "Design the Medallion Architecture and Star Schema ERD targeting PostgreSQL on Neon based on the approved discovery report."
---

# Skill 02: Data Warehouse Architecture (Star Schema)

**Input:** Approved `docs/01_discovery_report.md`
**Output Artifact:** `docs/02_architecture_erd.md`

## Instructions:
1. **Medallion Architecture Design:**
   - Define a 3-layer architecture targeting **PostgreSQL (Neon)**:
     - **Bronze (`raw` schema):** Exact 1:1 mirror of the 9 Olist CSV tables.
     - **Silver (`staging` schema - `stg_*`):** Cleaned, deduplicated, standardized column names, cast timestamps, and translated product categories.
     - **Gold (`marts` schema - `fct_*` & `dim_*`):** Business-ready Star Schema optimized for Looker Studio and Text-to-SQL.
2. **Star Schema & Grain Definition:**
   - Explicitly specify the **grain (granularity)** for every Fact table to prevent fan-out issues:
     - `fct_orders` (Grain: one row per order line item `order_id + order_item_id`, including SLA delivery variance flags and review scores).
     - `fct_payments` (Grain: one row per payment sequence `order_id + payment_sequential`, explicitly flagging BNPL installments `is_bnpl`).
   - Define Dimension tables: `dim_customers` (using `customer_unique_id` + RFM metrics), `dim_products` (with English categories & volume), `dim_sellers`, and `dim_date`.
3. **Visual ER Diagram (Mermaid.js):**
   - Include a complete `mermaid` `erDiagram` inside `docs/02_architecture_erd.md` detailing Primary Keys (`PK`), Foreign Keys (`FK`), column data types, and relationships.
4. **Stop for Expert Approval & Git Commit:**
   - Write the full specification to `docs/02_architecture_erd.md`.
   - Present a concise summary to the user and **STOP for approval**.
   - **Post-Approval Git Action:** Once the user approves (`OK`), run `git status --short` to verify no secrets or raw files are staged, then execute `git add docs/02_architecture_erd.md`, `git commit -m "docs(architecture): define Medallion layers and Star Schema ERD"`, and `git push`.
