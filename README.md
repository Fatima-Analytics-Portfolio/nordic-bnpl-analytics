# Nordic E-Commerce & BNPL Analytics Platform

An end-to-end **Analytics Engineering & GenAI** portfolio platform built on **Neon Serverless PostgreSQL**, **dbt Core**, **GitHub Actions CI/CD**, **Looker Studio**, and a metadata-driven **Google Gemini 2.5 Flash Text-to-SQL** Streamlit application.

Framed around **Nordic E-Commerce & Buy-Now-Pay-Later (BNPL)** unit economics, the project transforms **1.55M+ raw marketplace records** (from the Olist E-Commerce dataset) into a fan-out-safe Medallion Star Schema, validates data quality through automated dbt tests, and exposes executive self-service analytics via natural language and BI reporting views.

---

## Live Demos

| Experience | Stack | Status / Link |
|---|---|---|
| **Ask Data AI (Text-to-SQL App)** | Streamlit Community Cloud + Gemini 2.5 Flash + Neon | [Live Streamlit App (Deploy Link Placeholder)](https://your-streamlit-app-url.streamlit.app) |
| **Executive BI Dashboard** | Google Looker Studio + Neon PostgreSQL (`vw_bi_*`) | [Live Looker Studio Dashboard (Link Placeholder)](https://lookerstudio.google.com/reporting/your-dashboard-id) |

---

## End-to-End Architecture

```mermaid
flowchart LR
    subgraph SRC["Source Layer"]
        CSV["9 Raw E-Commerce CSVs<br/>1,550,829 Rows"]
    end

    subgraph BRONZE["Bronze: raw Schema (Neon PostgreSQL)"]
        RAW["9 Raw Mirror Tables<br/>Batch Loaded via psycopg2"]
    end

    subgraph SILVER["Silver: staging Schema (dbt Views + Ephemeral)"]
        STG["9 Staging Views (stg_*)<br/>Type Casting, Zip Zero-Padding,<br/>Geo Outlier Filtering & Translations"]
        INT["3 Ephemeral Pre-Aggregations (int_*)<br/>Fan-Out Prevention at Order & Customer Grain"]
    end

    subgraph GOLD["Gold: marts Schema (dbt Tables + Indexes)"]
        FCT["fct_orders (112,650 rows)<br/>fct_payments (103,886 rows)"]
        DIM["dim_customers (96,096) | dim_products (32,951)<br/>dim_sellers (3,095) | dim_date (1,096)"]
    end

    subgraph CI["CI/CD & Governance"]
        GHA["GitHub Actions (dbt_ci.yml)<br/>Automated dbt debug + dbt build on Neon"]
    end

    subgraph CONSUME["Consumption Layer"]
        APP["Ask Data AI (Streamlit)<br/>Gemini 2.5 Flash + 4-Layer SQL Guardrail"]
        BI["Looker Studio (3-Page Dashboard)<br/>vw_bi_* Reporting Views"]
    end

    CSV -->|"scripts/load_to_postgres.py"| RAW
    RAW --> STG
    STG --> INT
    STG --> FCT
    STG --> DIM
    INT --> FCT
    INT --> DIM
    GOLD -.->|"schema.yml Tests"| GHA
    GOLD -->|"schema.yml Grounding + Read-Only SQL"| APP
    GOLD --> BI
```

---

## Key Analytics Engineering Highlights

- **Strict Fan-Out Prevention:** Resolves many-to-many join inflation across multi-item orders (`112,650` items), split payment tenders (`103,886` payments), multi-review orders, and geolocation zip clusters (`1,000,163` → `19,015` deduplicated prefixes) using ephemeral intermediate models (`int_order_payments`, `int_order_reviews`, `int_customer_metrics`).
- **Nordic BNPL Domain Modeling:** Maps payment tenders into Nordic fintech categories (`BNPL Installments`, `Card Pay Now`, `30-Day Invoice / Bank Transfer`, `Instant Debit`, `Promotional Voucher`) and tracks installment tiers (`Upfront (1x)` through `Long-Term (>12x)`), AOV lift, and acquisition-channel BNPL adoption.
- **Customer Resolution & RFM Segmentation:** Unifies checkout-scoped `customer_id` tokens into persistent `customer_unique_id` entities (`96,096` customers) to compute true repeat purchase rates, acquisition cohorts, and 6-tier RFM lifecycle segments.
- **Logistics SLA & CSAT Attribution:** Separates merchant dispatch latency (`seller_handoff_days`, `is_late_seller_dispatch`) from carrier transit (`transit_days`, `sla_variance_days`, `is_late_delivery`) while flagging inverted-timestamp source anomalies without dropping historical records.
- **4-Layer Text-to-SQL Validation Pipeline (`ask_data_app/app.py`):**
  1. **Layer 1 — Semantic Grounding:** Dynamically parses `dbt_project/models/marts/schema.yml` and injects grain/KPI rules into `gemini-2.5-flash` with structured JSON output.
  2. **Layer 2 — Read-Only SQL Guardrail:** Enforces single-statement `SELECT`/`WITH` execution, blocks DML/DDL keywords (`DROP`, `DELETE`, `UPDATE`, `INSERT`, `ALTER`, `TRUNCATE`, etc.), runs inside a PostgreSQL `READ ONLY` session with a 15s statement timeout, and enforces `LIMIT 1000`.
  3. **Layer 3 — Self-Correction Loop:** Catches PostgreSQL execution errors and automatically sends the failed SQL + database error back to Gemini (up to 2 retries) to self-heal before rendering.
  4. **Layer 4 — Sanity Check:** Gracefully handles empty (`0 rows`) result sets with actionable rephrasing guidance alongside interactive Plotly charts and a SQL transparency expander.

---

## 5-Skill Agentic Workflow (Human-in-the-Loop)

This repository was engineered using a structured **5-Skill Agentic Workflow** (`.agents/skills/`) with mandatory human approval gates between every phase:

| Phase | Skill | Key Deliverables |
|---|---|---|
| **01** | `01-discovery` | Python profiling of all 9 CSVs (`1,550,829` rows), join fan-out audit, and [01_discovery_report.md](docs/01_discovery_report.md) |
| **02** | `02-architecture` | Medallion Star Schema blueprint, explicit table grains, and Mermaid ERD in [02_architecture_erd.md](docs/02_architecture_erd.md) |
| **03** | `03-dbt-pipeline` | Bronze loader ([load_to_postgres.py](scripts/load_to_postgres.py)), dbt Silver/Gold models (`dbt_project/`), `schema.yml` tests, and [dbt_ci.yml](.github/workflows/dbt_ci.yml) |
| **04** | `04-ask-data-app` | Metadata-driven Streamlit GenAI app ([ask_data_app/app.py](ask_data_app/app.py)) + portfolio documentation (`README.md`) |
| **05** | `05-bi-dashboard-specs` | Looker Studio-ready `vw_bi_*` dbt views and 3-page executive BI dashboard specifications |

---

## Repository Structure

```text
nordic-bnpl-analytics/
├── .agents/skills/              # 5-stage agentic engineering skill definitions
├── .github/workflows/
│   └── dbt_ci.yml               # Automated dbt debug & dbt build on push/PR to main
├── ask_data_app/
│   ├── app.py                   # Streamlit Ask Data AI app (Gemini 2.5 Flash + 4-layer SQL pipeline)
│   └── requirements.txt         # Runtime dependencies for Streamlit Community Cloud
├── dbt_project/
│   ├── dbt_project.yml          # Medallion materialization config (staging=view, marts=table)
│   ├── profiles.yml             # Env-var driven PostgreSQL profile (Neon compatible)
│   ├── macros/                  # Custom schema naming & macro region mappings
│   └── models/
│       ├── staging/             # 9 Silver views + sources.yml + schema.yml
│       ├── intermediate/        # 3 Ephemeral fan-out prevention models
│       └── marts/               # 6 Gold Star Schema tables + rich schema.yml metadata
├── docs/
│   ├── 01_discovery_report.md   # Dataset audit & Nordic BNPL business framing
│   └── 02_architecture_erd.md   # Star Schema ERD & storage strategy
├── scripts/
│   ├── load_to_postgres.py      # Fast COPY-based Bronze ingestion to Neon
│   └── verify_warehouse.py      # Warehouse row-count & integrity check script
├── requirements.txt             # dbt & ingestion dependencies (used by GitHub Actions)
└── README.md
```

---

## Local Setup & Deployment

### Prerequisites
- Python **3.11+** (3.12 recommended)
- A **Neon PostgreSQL** database (`DATABASE_URL`)
- A **Google Gemini API Key** (`GEMINI_API_KEY`) for the Ask Data app

### 1. Clone & Configure Environment

```bash
git clone https://github.com/Fatima-Analytics-Portfolio/nordic-bnpl-analytics.git
cd nordic-bnpl-analytics

python -m venv .venv
# Windows PowerShell: .\.venv\Scripts\Activate.ps1
# macOS/Linux:        source .venv/bin/activate
```

Create a `.env` file in the repository root (excluded from Git via `.gitignore`):

```env
DATABASE_URL=postgresql://<user>:<password>@<neon-host>/<dbname>?sslmode=require
GEMINI_API_KEY=<your-google-gemini-api-key>
```

### 2. Run the dbt Pipeline (Optional if Warehouse Already Built)

```bash
pip install -r requirements.txt
# Place raw Olist CSVs in data/raw/ and ingest Bronze tables:
python scripts/load_to_postgres.py

cd dbt_project
dbt debug --profiles-dir .
dbt build --profiles-dir .
```

### 3. Run the Ask Data AI App Locally

```bash
pip install -r ask_data_app/requirements.txt
streamlit run ask_data_app/app.py
```

### 4. Deploy to Streamlit Community Cloud

1. Push your repository to GitHub (ensure `.env` and `data/raw/` remain untracked).
2. In **Streamlit Community Cloud**, create a new app pointing to:
   - **Repository:** `Fatima-Analytics-Portfolio/nordic-bnpl-analytics`
   - **Branch:** `main`
   - **Main file path:** `ask_data_app/app.py` (Streamlit automatically installs `ask_data_app/requirements.txt` alongside root dependencies).
3. Add the following keys under **App Settings → Secrets**:

```toml
DATABASE_URL = "postgresql://<user>:<password>@<neon-host>/<dbname>?sslmode=require"
GEMINI_API_KEY = "<your-google-gemini-api-key>"
```
