\---

name: 04-ask-data-app

description: "Build a metadata-driven Streamlit Text-to-SQL GenAI app powered by Google Gemini and dbt schema.yml, plus a portfolio README."

\---



\# Skill 04: "Ask Data" GenAI App (Text-to-SQL) \& GitHub README



\*\*Input:\*\* Approved `dbt\_project/` (`schema.yml` \& Mart models in Neon PostgreSQL)

\*\*Output Artifacts:\*\* `ask\_data\_app/app.py`, `ask\_data\_app/requirements.txt`, and root `README.md`



\## Instructions:

1\. \*\*Metadata-Driven Context Loader:\*\*

&#x20;  - Write a helper function in `ask\_data\_app/app.py` that dynamically parses `dbt\_project/models/marts/schema.yml` (and staging `schema.yml` if needed) to extract table names, grain, column descriptions, and KPI definitions.

&#x20;  - Inject this semantic context into the Gemini System Prompt so the model understands Nordic E-Commerce \& BNPL business logic without hallucinating column names.



2\. \*\*4-Layer Validation \& Self-Correction Pipeline:\*\*

&#x20;  - \*\*Layer 1 (Semantic Grounding):\*\* Instruct `gemini-2.5-flash` (using `google-genai` SDK) to return structured JSON: `{"sql": "...", "chart\_type": "bar|line|pie|metric|none", "x\_col": "...", "y\_col": "...", "insight": "..."}`.

&#x20;  - \*\*Layer 2 (Read-Only SQL Guardrail):\*\* Validate generated SQL before execution; strictly allow only `SELECT` or `WITH` statements and block any DML/DDL keywords (`DROP`, `DELETE`, `UPDATE`, `INSERT`, `ALTER`, `TRUNCATE`). Automatically append `LIMIT 1000` if no limit exists.

&#x20;  - \*\*Layer 3 (Self-Correction Loop):\*\* If PostgreSQL raises a syntax or execution error, catch the error message and send the failed SQL + error back to Gemini (up to 2 retries) to self-heal the query before displaying anything to the user.

&#x20;  - \*\*Layer 4 (Sanity Check):\*\* Handle `0 rows` gracefully with a helpful message suggesting how the user can rephrase their question.



3\. \*\*Executive UI/UX (`ask\_data\_app/app.py`):\*\*

&#x20;  - Use `st.set\_page\_config(page\_title="Nordic BNPL Ask Data AI", layout="wide")`.

&#x20;  - \*\*Top KPI Bar:\*\* Display 3 live KPI cards (`st.metric`) queried directly from Neon (Total GMV/Revenue, BNPL Adoption %, Average Delivery Review Score).

&#x20;  - \*\*Sidebar:\*\* Show clickable sample business questions (e.g., \*"Compare AOV between BNPL installments and upfront payments"\*, \*"Which product categories suffer most from late delivery SLA breaches?"\*, \*"Show monthly revenue trend by customer region"\*) and an expandable Data Dictionary loaded from `schema.yml`.

&#x20;  - \*\*Main Chat Output:\*\* Display the executive insight, an interactive `plotly.express` chart (when applicable), the clean data table, and an `st.expander("🔍 View Generated SQL")` for technical transparency.

&#x20;  - \*\*Cloud Secrets Compatibility:\*\* Read `DATABASE\_URL` and `GEMINI\_API\_KEY` from `st.secrets` first, falling back to `os.getenv` / `.env` for local runs.



4\. \*\*Portfolio-Grade `README.md`:\*\*

&#x20;  - Generate a clean, recruiter-focused `README.md` in the root folder containing:

&#x20;    - Project overview framed around Nordic E-Commerce \& BNPL analytics engineering.

&#x20;    - Live Demo links section (with clear placeholders for \*\*Streamlit Cloud App\*\* and \*\*Looker Studio Dashboard\*\*).

&#x20;    - Complete \*\*Mermaid.js\*\* end-to-end architecture diagram.

&#x20;    - Highlight of the 5-Skill Agentic Workflow with Human-in-the-Loop governance.

&#x20;    - Clear setup instructions for running locally or deploying to Streamlit Community Cloud.



5\. \*\*Test, Stop for Approval \& Git Commit:\*\*

&#x20;  - Test `ask\_data\_app/app.py` locally against Neon using at least 3 analytical questions to verify SQL generation, chart rendering, and read-only safety.

&#x20;  - Present a summary and \*\*STOP for approval\*\* before moving to Skill 05.

&#x20;  - \*\*Post-Approval Git Action:\*\* Once the user approves (`OK`), run `git status --short` to verify no secrets are staged, then execute `git add ask\_data\_app/ README.md`, `git commit -m "feat(genai): build metadata-driven Ask Data Streamlit app and project README"`, and `git push`.



