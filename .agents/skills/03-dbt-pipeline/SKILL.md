---
name: 03-dbt-pipeline
description: "Ingest raw Olist CSVs into Neon PostgreSQL Bronze layer and build dbt Core Silver and Gold models with tests and CI/CD."
---

# Skill 03: dbt Core Pipeline & Data Quality Tests

**Input:** Approved `docs/02_architecture_erd.md` and `DATABASE_URL` in `.env`
**Output Artifacts:** `scripts/load_to_postgres.py`, `dbt_project/` (models, `schema.yml`, `profiles.yml`), and `.github/workflows/dbt_ci.yml`

## Instructions:
1. **Fast Bronze Ingestion (`scripts/load_to_postgres.py`):**
   - Load `DATABASE_URL` from `.env` using `python-dotenv`.
   - Create a `raw` schema in Neon PostgreSQL if it does not exist.
   - Ingest all 9 CSV files from `data/raw/` into corresponding `raw.*` tables using fast batch loading (`psycopg2` `copy_expert` or chunked `to_sql(..., method='multi', chunksize=5000)`) so ingestion finishes within seconds and stays well below Neon's 500MB free limit.
   - Execute `scripts/load_to_postgres.py` and verify row counts in `raw.*`.

2. **dbt Core Project Setup (`dbt_project/`):**
   - Initialize a dbt project (`dbt-postgres`) configured to read credentials securely from environment variables (`env_var('DATABASE_URL')` or parsed host/user/password/dbname env vars) in a local `profiles.yml` (use pure `env_var()` references so it is safe to commit).
   - **Silver Layer (`models/staging/stg_*.sql`):** Clean column names, cast timestamps, handle nulls, and join English category translations.
   - **Gold Layer (`models/marts/fct_*.sql` & `dim_*.sql`):** Build the Star Schema (`fct_orders`, `fct_payments`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_date`) strictly following the grain defined in `docs/02_architecture_erd.md`, including `is_bnpl`, `sla_variance_days`, `is_late_delivery`, and customer `rfm_segment`.

3. **Metadata & Data Quality Tests (`schema.yml`):**
   - Write comprehensive `schema.yml` files for all Staging and Mart models.
   - Include rich business descriptions for every table and column (explaining BNPL installments, SLA metrics, and grain) because the GenAI app in Skill 04 relies on this metadata.
   - Add standard dbt tests (`unique`, `not_null`, `relationships`, and `accepted_values`) on primary/foreign keys and status columns.
   - Run `dbt build` locally against Neon and fix any SQL or test errors until 100% pass.

4. **CI/CD Automation (`.github/workflows/dbt_ci.yml`):**
   - Create a GitHub Actions workflow triggered on `push` and `pull_request` to `main`.
   - Configure it to install `dbt-postgres`, connect to Neon using GitHub Repository Secrets, and execute `dbt build`.

5. **Stop for Expert Approval & Git Commit:**
   - Summarize the tables created in Neon, row counts, and `dbt build` test results.
   - **STOP for approval** before moving to Skill 04.
   - **Post-Approval Git Action:** Once the user approves (`OK`), run `git status --short` to ensure `.env` and `data/raw/` are excluded, then execute `git add scripts/ dbt_project/ .github/ requirements.txt`, `git commit -m "feat(dbt): build Bronze ingestion, Star Schema marts, data tests, and CI"`, and `git push`.
