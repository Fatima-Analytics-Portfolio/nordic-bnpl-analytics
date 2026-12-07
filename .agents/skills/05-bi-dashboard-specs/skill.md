\---

name: 05-bi-dashboard-specs

description: "Create Looker Studio-ready SQL views in Neon and generate a comprehensive 3-page Executive BI Dashboard blueprint."

\---



\# Skill 05: BI Dashboard Blueprint \& Looker Studio Views



\*\*Input:\*\* Approved dbt Mart models (`fct\_\*` and `dim\_\*` in Neon PostgreSQL)

\*\*Output Artifacts:\*\* `dbt\_project/models/marts/bi\_views/` (3 Looker-ready views) and `docs/05\_dashboard\_specs.md`



\## Instructions:

1\. \*\*Create Looker-Optimized SQL Views (dbt):\*\*

&#x20;  - Because Looker Studio performs fastest with flat, pre-joined reporting views when connected to PostgreSQL, create 3 lightweight dbt views inside `dbt\_project/models/marts/bi\_views/`:

&#x20;    - `vw\_bi\_executive\_bnpl`: Joins `fct\_orders`, `fct\_payments`, `dim\_date`, and `dim\_products` for revenue, AOV, and BNPL installment analysis.

&#x20;    - `vw\_bi\_customer\_rfm`: Exposes `dim\_customers` with RFM segments, lifetime spend, repeat purchase flags, and regional breakdowns.

&#x20;    - `vw\_bi\_logistics\_sla`: Joins `fct\_orders`, `dim\_sellers`, and `dim\_date` for delivery times, SLA breach rates, and review score correlations.

&#x20;  - Run `dbt run --select bi\_views` to materialize these views in Neon PostgreSQL.



2\. \*\*3-Page Dashboard Blueprint (`docs/05\_dashboard\_specs.md`):\*\*

&#x20;  - Design a clear, step-by-step build guide for \*\*Looker Studio\*\* tailored to Nordic fintech/e-commerce executive standards:

&#x20;    - \*\*Page 1: Executive Overview \& BNPL Adoption\*\* (KPI scorecards, Monthly GMV \& BNPL Share trend, Installment distribution bar chart, Top categories by revenue).

&#x20;    - \*\*Page 2: Customer Retention \& RFM Segmentation\*\* (RFM segment breakdown, Repeat vs. One-time buyer revenue, Regional customer concentration map/bar chart).

&#x20;    - \*\*Page 3: Logistics SLA \& Customer Satisfaction\*\* (On-time vs. Late delivery rate, Scatter/Bar correlation between `sla\_variance\_days` and `review\_score`, Worst-performing routes/categories).

&#x20;  - For every single chart, explicitly list: \*\*Data Source View\*\*, \*\*Chart Type\*\*, \*\*Dimension (X-axis)\*\*, \*\*Metric (Y-axis)\*\*, and any \*\*Looker Studio Calculated Field formulas\*\*.



3\. \*\*UI/UX Wireframes \& Styling Guide:\*\*

&#x20;  - Include clean ASCII layout wireframes for all 3 pages and a cohesive Nordic color palette (Hex codes for primary, secondary, BNPL highlight, and SLA alert colors).



4\. \*\*Stop for Final Approval \& Git Commit:\*\*

&#x20;  - Save the guide to `docs/05\_dashboard\_specs.md`.

&#x20;  - Summarize the Looker Studio connection steps for the user and \*\*STOP for final approval\*\*.

&#x20;  - \*\*Post-Approval Git Action:\*\* Once the user approves (`OK`), run `git status --short`, then execute `git add dbt\_project/ docs/05\_dashboard\_specs.md`, `git commit -m "docs(bi): add Looker Studio reporting views and 3-page dashboard blueprint"`, and `git push`.



