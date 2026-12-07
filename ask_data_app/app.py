from __future__ import annotations

import json
import os
import re
from pathlib import Path
from typing import Any, Literal

import pandas as pd
import plotly.express as px
import psycopg2
import sqlparse
import streamlit as st
import yaml
from dotenv import load_dotenv
from google import genai
from google.genai import errors as genai_errors
from google.genai import types
from pydantic import BaseModel, Field

# ---------------------------------------------------------------------------
# Paths & Environment Configuration
# ---------------------------------------------------------------------------
REPO_ROOT = Path(__file__).resolve().parent.parent
MARTS_SCHEMA_PATH = REPO_ROOT / "dbt_project" / "models" / "marts" / "schema.yml"
STAGING_SCHEMA_PATH = REPO_ROOT / "dbt_project" / "models" / "staging" / "schema.yml"
GEMINI_MODEL_CANDIDATES = (
    "gemini-2.5-flash",
    "gemini-3.5-flash-lite",
    "gemini-3.5-flash",
)
MAX_CORRECTION_RETRIES = 2
_ACTIVE_GEMINI_MODEL: str | None = None

load_dotenv(REPO_ROOT / ".env")

FORBIDDEN_SQL_KEYWORDS = (
    "DROP",
    "DELETE",
    "UPDATE",
    "INSERT",
    "ALTER",
    "TRUNCATE",
    "CREATE",
    "GRANT",
    "REVOKE",
    "REPLACE",
    "MERGE",
    "CALL",
    "EXECUTE",
    "COPY",
    "VACUUM",
    "LOCK",
    "COMMENT",
)

SAMPLE_QUESTIONS = [
    "Compare AOV between BNPL installments and upfront payments",
    "Which product categories suffer most from late delivery SLA breaches?",
    "Show monthly revenue trend by customer region",
    "What is the Gross Payment Volume and order share by Nordic payment method?",
    "How do customer lifetime spend and repeat rates vary across RFM segments?",
]


class SQLValidationError(ValueError):
    """Raised when generated SQL fails Layer 2 read-only safety validation."""


class GeminiSQLPlan(BaseModel):
    """Structured response contract returned by Gemini 2.5 Flash (Layer 1)."""

    sql: str = Field(
        description="Valid, read-only PostgreSQL SELECT or WITH query targeting marts.* tables."
    )
    chart_type: Literal["bar", "line", "pie", "metric", "none"] = Field(
        description="Recommended visualization type for the query result."
    )
    x_col: str | None = Field(
        default=None,
        description="Column name for x-axis (or pie names), or null when chart_type is metric/none.",
    )
    y_col: str | None = Field(
        default=None,
        description="Column name for y-axis (or pie values / metric value), or null when chart_type is none.",
    )
    insight: str = Field(
        description="Concise 1-2 sentence executive explanation of what the query answers and any metric caveats."
    )


# ---------------------------------------------------------------------------
# Secrets & Database Helpers
# ---------------------------------------------------------------------------
def get_secret(key: str) -> str | None:
    """Read secret from Streamlit Cloud st.secrets first, falling back to env vars."""
    try:
        if key in st.secrets:
            value = st.secrets[key]
            if value:
                return str(value)
    except Exception:
        # Local runs without .streamlit/secrets.toml raise StreamlitSecretNotFoundError
        pass
    return os.getenv(key)


def get_db_connection(database_url: str) -> psycopg2.extensions.connection:
    """Open a read-only PostgreSQL connection to Neon."""
    conn = psycopg2.connect(database_url, connect_timeout=10)
    conn.set_session(readonly=True, autocommit=False)
    return conn


def execute_readonly_sql(sql: str, database_url: str) -> pd.DataFrame:
    """Execute a validated SQL query in a read-only transaction with statement timeout."""
    conn = get_db_connection(database_url)
    try:
        with conn.cursor() as cur:
            cur.execute("SET LOCAL statement_timeout = '15000';")
            cur.execute(sql)
            rows = cur.fetchall()
            columns = [desc[0] for desc in cur.description] if cur.description else []
        conn.rollback()
        return pd.DataFrame(rows, columns=columns)
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


# ---------------------------------------------------------------------------
# Metadata-Driven Context Loader (dbt schema.yml)
# ---------------------------------------------------------------------------
def _extract_accepted_values(column: dict[str, Any]) -> list[Any] | None:
    """Extract accepted_values list from dbt column data_tests if present."""
    for test in column.get("data_tests", []) or []:
        if isinstance(test, dict) and "accepted_values" in test:
            av = test["accepted_values"]
            if isinstance(av, dict):
                args = av.get("arguments", av)
                if isinstance(args, dict) and "values" in args:
                    return list(args["values"])
    return None


@st.cache_data(show_spinner=False)
def load_dbt_metadata(
    marts_path: str = str(MARTS_SCHEMA_PATH),
    staging_path: str = str(STAGING_SCHEMA_PATH),
) -> tuple[list[dict[str, Any]], str]:
    """Parse dbt schema.yml files into sidebar dictionary structures and LLM semantic context."""
    marts_file = Path(marts_path)
    staging_file = Path(staging_path)

    marts_yaml = yaml.safe_load(marts_file.read_text(encoding="utf-8")) if marts_file.exists() else {}
    staging_yaml = (
        yaml.safe_load(staging_file.read_text(encoding="utf-8")) if staging_file.exists() else {}
    )

    marts_models = marts_yaml.get("models", []) or []
    staging_models = staging_yaml.get("models", []) or []

    lines: list[str] = [
        "=== NORDIC E-COMMERCE & BNPL STAR SCHEMA (PostgreSQL `marts` schema) ===",
        "CRITICAL GRAIN & KPI RULES:",
        "1. Always schema-qualify Gold tables with `marts.` (e.g. `marts.fct_orders`, `marts.fct_payments`, `marts.dim_customers`, `marts.dim_products`, `marts.dim_sellers`, `marts.dim_date`).",
        "2. `marts.fct_orders` grain is line-item `(order_id, order_item_id)`. Use `COUNT(DISTINCT order_id)` for order counts, `SUM(item_price)` for item GMV, and `SUM(item_total_value)` for item GMV + freight. NEVER sum `order_payment_total` directly across `fct_orders` rows because multi-item orders repeat it.",
        "3. `marts.fct_payments` grain is payment tender `(order_id, payment_sequential)`. Use `SUM(payment_value)` for Gross Payment Volume (GPV). For order-level AOV by BNPL vs Upfront, compute `ROUND(SUM(payment_value)::numeric / NULLIF(COUNT(DISTINCT order_id), 0), 2)` from `marts.fct_payments` grouped by `is_order_bnpl` (or deduplicate `fct_orders` at `order_id` grain).",
        "4. `is_bnpl = TRUE` means credit card with > 1 installment (BNPL installment financing). `is_order_bnpl = TRUE` on `fct_payments` means any tender on that order used BNPL installments.",
        "5. Delivery SLA metrics (`is_late_delivery`, `sla_variance_days`, `review_score`) live on `marts.fct_orders`. Filter `order_status = 'delivered'` and `is_late_delivery IS NOT NULL` when computing SLA breach rates.",
        "6. For clean monthly trend analyses, join `marts.dim_date` on `purchase_date_key = date_key` and filter `is_full_dataset_month = TRUE` (2017-01 to 2018-08) unless the user requests boundary months.",
        "7. Always cast denominators to `::numeric` and wrap division in `NULLIF(..., 0)` to avoid integer division or division-by-zero errors in PostgreSQL.",
        "",
        "--- GOLD MART TABLES & COLUMNS ---",
    ]

    for model in marts_models:
        model_name = model.get("name", "")
        model_desc = " ".join(str(model.get("description", "")).split())
        lines.append(f"\nTable: marts.{model_name}")
        lines.append(f"Description: {model_desc}")
        lines.append("Columns:")
        for col in model.get("columns", []) or []:
            col_name = col.get("name", "")
            col_desc = " ".join(str(col.get("description", "")).split())
            accepted = _extract_accepted_values(col)
            accepted_note = f" [Allowed: {', '.join(map(str, accepted))}]" if accepted else ""
            lines.append(f"  - {col_name}: {col_desc}{accepted_note}")

    if staging_models:
        lines.append("\n--- SILVER STAGING VIEWS (reference only if Gold marts lack a field, e.g. review text) ---")
        for model in staging_models:
            model_name = model.get("name", "")
            model_desc = " ".join(str(model.get("description", "")).split())
            col_names = ", ".join(c.get("name", "") for c in (model.get("columns", []) or []))
            lines.append(f"  - staging.{model_name}: {model_desc} | Columns: {col_names}")

    return marts_models, "\n".join(lines)


# ---------------------------------------------------------------------------
# Layer 2: Read-Only SQL Guardrail
# ---------------------------------------------------------------------------
def _strip_comments_and_literals(sql: str) -> str:
    """Remove SQL comments and single-quoted string literals for safe keyword scanning."""
    no_block_comments = re.sub(r"/\*[\s\S]*?\*/", " ", sql)
    no_line_comments = re.sub(r"--[^\n]*", " ", no_block_comments)
    # Replace escaped quotes '' inside string literals, then strip '...'
    no_escaped_quotes = no_line_comments.replace("''", " ")
    return re.sub(r"'[^']*'", " '' ", no_escaped_quotes)


def _has_top_level_limit(statement: sqlparse.sql.Statement) -> bool:
    """Return True if the outer SELECT statement already specifies a top-level LIMIT clause."""
    for token in statement.tokens:
        if token.ttype is sqlparse.tokens.Keyword and token.normalized == "LIMIT":
            return True
    return False


def validate_readonly_sql(raw_sql: str) -> str:
    """
    Layer 2 Read-Only SQL Guardrail:
    - Strips markdown fences and verifies a single statement
    - Allows only SELECT or WITH queries
    - Blocks DDL/DML and dangerous PostgreSQL functions
    - Appends LIMIT 1000 if no outer LIMIT clause is present
    """
    if not raw_sql or not raw_sql.strip():
        raise SQLValidationError("Generated SQL is empty.")

    cleaned = raw_sql.strip()
    fence_match = re.match(r"^```(?:sql)?\s*([\s\S]*?)\s*```$", cleaned, re.IGNORECASE)
    if fence_match:
        cleaned = fence_match.group(1).strip()

    parsed = [
        stmt
        for stmt in sqlparse.parse(cleaned)
        if str(stmt).strip() and str(stmt).strip() != ";"
    ]
    if len(parsed) != 1:
        raise SQLValidationError(
            "Only a single read-only SQL statement is permitted (multiple or empty statements blocked)."
        )

    stmt = parsed[0]
    stripped_for_scan = _strip_comments_and_literals(cleaned).strip()
    leading_token_match = re.match(r"^[\(\s]*([A-Za-z_]+)", stripped_for_scan)
    first_keyword = leading_token_match.group(1).upper() if leading_token_match else ""

    if first_keyword not in {"SELECT", "WITH"}:
        raise SQLValidationError(
            f"Read-only guardrail blocked query starting with '{first_keyword or 'UNKNOWN'}'. Only SELECT or WITH queries are allowed."
        )

    stmt_type = (stmt.get_type() or "").upper()
    if stmt_type not in {"SELECT", "UNKNOWN"}:
        raise SQLValidationError(
            f"Read-only guardrail blocked '{stmt_type}' statement. Only SELECT queries are allowed."
        )

    for kw in FORBIDDEN_SQL_KEYWORDS:
        if re.search(rf"\b{kw}\b", stripped_for_scan, re.IGNORECASE):
            raise SQLValidationError(
                f"Read-only guardrail blocked forbidden keyword '{kw}'."
            )

    if re.search(r"\bSELECT\b[\s\S]*\bINTO\b", stripped_for_scan, re.IGNORECASE):
        raise SQLValidationError("Read-only guardrail blocked 'SELECT ... INTO' statement.")

    if re.search(r"\bpg_(?:sleep|terminate_backend|cancel_backend)\b", stripped_for_scan, re.IGNORECASE):
        raise SQLValidationError("Read-only guardrail blocked restricted system function.")

    final_sql = cleaned.rstrip().rstrip(";").rstrip()
    reparsed = sqlparse.parse(final_sql)[0]
    if not _has_top_level_limit(reparsed):
        final_sql = f"{final_sql}\nLIMIT 1000"

    return final_sql


# ---------------------------------------------------------------------------
# Layers 1 & 3: Gemini Text-to-SQL & Self-Correction Pipeline
# ---------------------------------------------------------------------------
def build_system_instruction(schema_context: str) -> str:
    """Construct the Gemini system prompt grounded in dbt schema.yml."""
    return (
        "You are a Principal Analytics Engineer for a Nordic E-Commerce & BNPL fintech platform.\n"
        "Translate the user's business question into a single, accurate, read-only PostgreSQL query "
        "against the Neon warehouse described below.\n\n"
        "OUTPUT RULES:\n"
        "- Return ONLY valid JSON matching the schema: "
        '{"sql": "...", "chart_type": "bar|line|pie|metric|none", "x_col": "...", "y_col": "...", "insight": "..."}.\n'
        "- Use ONLY PostgreSQL syntax and ONLY tables/columns defined in the metadata below.\n"
        "- NEVER invent columns or tables. NEVER emit DML/DDL (INSERT, UPDATE, DELETE, DROP, ALTER, TRUNCATE, CREATE).\n"
        "- Use lowercase snake_case column aliases in your SELECT list so `x_col` and `y_col` match the returned DataFrame columns exactly.\n"
        "- For `chart_type`, choose:\n"
        "  * `line` for time-series trends (e.g., by `year_month` or `date_key`).\n"
        "  * `bar` for category/segment/region comparisons.\n"
        "  * `pie` only for small part-to-whole breakdowns (<= 6 slices).\n"
        "  * `metric` for single-row scalar KPI outputs.\n"
        "  * `none` if tabular only.\n"
        "- If the user asks to modify, delete, or drop data, still refuse or do not emit mutating SQL.\n\n"
        f"{schema_context}"
    )


def _call_gemini_for_sql(
    client: genai.Client,
    system_instruction: str,
    prompt: str,
) -> tuple[GeminiSQLPlan, str]:
    """Invoke Gemini Flash with structured JSON output and automatic 404 model fallback."""
    global _ACTIVE_GEMINI_MODEL

    env_override = get_secret("GEMINI_MODEL")
    if _ACTIVE_GEMINI_MODEL:
        candidates = [_ACTIVE_GEMINI_MODEL]
    elif env_override:
        candidates = [env_override, *GEMINI_MODEL_CANDIDATES]
    else:
        candidates = list(GEMINI_MODEL_CANDIDATES)

    last_exc: Exception | None = None
    for model_name in dict.fromkeys(candidates):
        try:
            response = client.models.generate_content(
                model=model_name,
                contents=prompt,
                config=types.GenerateContentConfig(
                    system_instruction=system_instruction,
                    temperature=0.1,
                    response_mime_type="application/json",
                    response_schema=GeminiSQLPlan,
                ),
            )
            _ACTIVE_GEMINI_MODEL = model_name
            if response.parsed is not None and isinstance(response.parsed, GeminiSQLPlan):
                return response.parsed, model_name
            raw_text = (response.text or "").strip()
            return GeminiSQLPlan.model_validate(json.loads(raw_text)), model_name
        except genai_errors.ClientError as exc:
            if getattr(exc, "code", None) == 404:
                last_exc = exc
                continue
            raise

    if last_exc:
        raise last_exc
    raise RuntimeError("No Gemini model candidates available.")


def run_text_to_sql_pipeline(
    question: str,
    schema_context: str,
    gemini_api_key: str,
    database_url: str,
    max_retries: int = MAX_CORRECTION_RETRIES,
) -> dict[str, Any]:
    """
    Execute the 4-layer Text-to-SQL pipeline:
      Layer 1: Metadata-grounded structured SQL generation via Gemini 2.5 Flash
      Layer 2: Read-only SQL guardrail + automatic LIMIT 1000
      Layer 3: Self-correction loop (up to 2 retries on PostgreSQL execution errors)
      Layer 4: 0-row sanity check metadata returned to UI
    """
    client = genai.Client(api_key=gemini_api_key)
    system_instruction = build_system_instruction(schema_context)

    current_prompt = f"User business question: {question}"
    attempts = 0
    last_error = ""
    plan: GeminiSQLPlan | None = None
    validated_sql = ""

    while attempts <= max_retries:
        attempts += 1
        plan, active_model = _call_gemini_for_sql(client, system_instruction, current_prompt)
        validated_sql = validate_readonly_sql(plan.sql)

        try:
            df = execute_readonly_sql(validated_sql, database_url)
            return {
                "question": question,
                "sql": validated_sql,
                "chart_type": plan.chart_type,
                "x_col": plan.x_col,
                "y_col": plan.y_col,
                "insight": plan.insight,
                "df": df,
                "attempts": attempts,
                "self_corrected": attempts > 1,
                "is_empty": df.empty,
                "model_used": active_model,
            }
        except psycopg2.Error as exc:
            last_error = str(exc).strip()
            if attempts > max_retries:
                raise RuntimeError(
                    f"PostgreSQL execution failed after {attempts} attempts. Last error: {last_error}"
                ) from exc
            current_prompt = (
                f"Original business question: {question}\n\n"
                f"Your previous SQL failed in PostgreSQL:\n```sql\n{validated_sql}\n```\n\n"
                f"PostgreSQL error message:\n{last_error}\n\n"
                "Fix the SQL query using ONLY valid columns and tables from the schema metadata, "
                "and return the corrected JSON object."
            )

    raise RuntimeError(f"Unexpected pipeline exit. Last error: {last_error}")


# ---------------------------------------------------------------------------
# Live Top KPI Bar
# ---------------------------------------------------------------------------
@st.cache_data(ttl=300, show_spinner=False)
def fetch_top_kpis(database_url: str) -> dict[str, Any]:
    """Query live warehouse KPIs directly from Neon marts.* tables."""
    payment_kpi_sql = """
        SELECT
            ROUND(SUM(payment_value)::numeric, 2) AS total_gpv,
            COUNT(DISTINCT order_id) AS total_paid_orders,
            ROUND(
                100.0 * COUNT(DISTINCT CASE WHEN is_order_bnpl THEN order_id END)::numeric
                / NULLIF(COUNT(DISTINCT order_id), 0),
                1
            ) AS bnpl_order_adoption_pct,
            ROUND(
                100.0 * SUM(CASE WHEN is_order_bnpl THEN payment_value ELSE 0 END)::numeric
                / NULLIF(SUM(payment_value), 0),
                1
            ) AS bnpl_gpv_share_pct
        FROM marts.fct_payments;
    """
    delivery_kpi_sql = """
        WITH order_grain AS (
            SELECT DISTINCT
                order_id,
                review_score,
                is_late_delivery
            FROM marts.fct_orders
            WHERE order_status = 'delivered'
        )
        SELECT
            ROUND(AVG(review_score)::numeric, 2) AS avg_review_score,
            ROUND(
                100.0 * COUNT(*) FILTER (WHERE is_late_delivery = FALSE)::numeric
                / NULLIF(COUNT(*) FILTER (WHERE is_late_delivery IS NOT NULL), 0),
                1
            ) AS on_time_sla_pct
        FROM order_grain;
    """
    pay_df = execute_readonly_sql(payment_kpi_sql, database_url)
    del_df = execute_readonly_sql(delivery_kpi_sql, database_url)

    pay_row = pay_df.iloc[0]
    del_row = del_df.iloc[0]
    return {
        "total_gpv": float(pay_row["total_gpv"] or 0),
        "total_paid_orders": int(pay_row["total_paid_orders"] or 0),
        "bnpl_order_adoption_pct": float(pay_row["bnpl_order_adoption_pct"] or 0),
        "bnpl_gpv_share_pct": float(pay_row["bnpl_gpv_share_pct"] or 0),
        "avg_review_score": float(del_row["avg_review_score"] or 0),
        "on_time_sla_pct": float(del_row["on_time_sla_pct"] or 0),
    }


# ---------------------------------------------------------------------------
# Visualization Renderer
# ---------------------------------------------------------------------------
def _resolve_col(df: pd.DataFrame, target: str | None) -> str | None:
    """Resolve column name case-insensitively against DataFrame columns."""
    if not target:
        return None
    if target in df.columns:
        return target
    lower_map = {c.lower(): c for c in df.columns}
    return lower_map.get(target.lower())


def render_chart(df: pd.DataFrame, chart_type: str, x_col: str | None, y_col: str | None) -> None:
    """Render an interactive Plotly chart or metric card from the query result."""
    if df.empty or chart_type == "none":
        return

    plot_df = df.copy()
    resolved_x = _resolve_col(plot_df, x_col)
    resolved_y = _resolve_col(plot_df, y_col)

    # Coerce numeric columns cleanly (PostgreSQL NUMERIC returns Python Decimal)
    for col in plot_df.columns:
        if plot_df[col].dtype == object:
            converted = pd.to_numeric(plot_df[col], errors="coerce")
            if converted.notna().sum() == plot_df[col].notna().sum() and plot_df[col].notna().any():
                plot_df[col] = converted

    if chart_type == "metric":
        cols = st.columns(min(len(plot_df.columns), 4))
        row = plot_df.iloc[0]
        for idx, col_name in enumerate(plot_df.columns[:4]):
            val = row[col_name]
            formatted = f"{val:,.2f}" if isinstance(val, float) else f"{val:,}" if isinstance(val, int) else str(val)
            cols[idx].metric(label=col_name.replace("_", " ").title(), value=formatted)
        return

    if not resolved_y or resolved_y not in plot_df.columns:
        numeric_cols = plot_df.select_dtypes(include="number").columns.tolist()
        resolved_y = numeric_cols[0] if numeric_cols else None

    if not resolved_x or resolved_x not in plot_df.columns:
        non_num_cols = [c for c in plot_df.columns if c != resolved_y]
        resolved_x = non_num_cols[0] if non_num_cols else None

    if not resolved_x or not resolved_y:
        return

    # Optional grouping color column (e.g., monthly trend by customer_region)
    extra_dims = [
        c
        for c in plot_df.columns
        if c not in {resolved_x, resolved_y} and not pd.api.types.is_numeric_dtype(plot_df[c])
    ]
    color_col = extra_dims[0] if extra_dims else None

    if chart_type == "line":
        fig = px.line(
            plot_df,
            x=resolved_x,
            y=resolved_y,
            color=color_col,
            markers=True,
            template="plotly_white",
        )
        fig.update_layout(height=420, margin=dict(l=20, r=20, t=30, b=20))
        st.plotly_chart(fig, width="stretch")
    elif chart_type == "bar":
        fig = px.bar(
            plot_df,
            x=resolved_x,
            y=resolved_y,
            color=color_col,
            barmode="group",
            text_auto=".2s",
            template="plotly_white",
        )
        fig.update_layout(height=420, margin=dict(l=20, r=20, t=30, b=20))
        st.plotly_chart(fig, width="stretch")
    elif chart_type == "pie":
        fig = px.pie(
            plot_df,
            names=resolved_x,
            values=resolved_y,
            hole=0.4,
            template="plotly_white",
        )
        fig.update_layout(height=400, margin=dict(l=20, r=20, t=30, b=20))
        st.plotly_chart(fig, width="stretch")


def render_assistant_result(payload: dict[str, Any]) -> None:
    """Render an assistant query response with insight, chart, table, and SQL expander."""
    st.markdown(payload["insight"])

    if payload.get("self_corrected"):
        st.caption(
            f"Self-corrected query automatically via Layer 3 validation ({payload['attempts']} attempts)."
        )

    if payload["is_empty"]:
        st.info(
            "Query executed cleanly but returned **0 rows**. Try broadening your filters "
            "(for example, the full-dataset window is `2017-01` to `2018-08`, and product categories use "
            "English snake_case names like `bed_bath_table` or `health_beauty`)."
        )
    else:
        render_chart(
            payload["df"],
            payload["chart_type"],
            payload.get("x_col"),
            payload.get("y_col"),
        )
        st.dataframe(payload["df"], width="stretch", hide_index=True)

    with st.expander("🔍 View Generated SQL"):
        st.code(payload["sql"], language="sql")


# ---------------------------------------------------------------------------
# Streamlit App Entrypoint
# ---------------------------------------------------------------------------
def main() -> None:
    st.set_page_config(
        page_title="Nordic BNPL Ask Data AI",
        page_icon="❄️",
        layout="wide",
    )

    database_url = get_secret("DATABASE_URL")
    gemini_api_key = get_secret("GEMINI_API_KEY")
    marts_models, schema_context = load_dbt_metadata()

    # Header
    st.title("❄️ Nordic BNPL — Ask Data AI")
    st.caption(
        "Metadata-driven Text-to-SQL analyst powered by Google Gemini 2.5 Flash, dbt `schema.yml`, and Neon PostgreSQL."
    )

    if not database_url:
        st.error(
            "Missing `DATABASE_URL`. Configure it in `.env` for local runs or in Streamlit Secrets (`st.secrets`)."
        )
        st.stop()

    # Top KPI Bar
    try:
        kpis = fetch_top_kpis(database_url)
        kpi1, kpi2, kpi3 = st.columns(3)
        kpi1.metric(
            label="Total Gross Payment Volume (BRL)",
            value=f"R$ {kpis['total_gpv'] / 1_000_000:.2f}M",
            delta=f"{kpis['total_paid_orders']:,} paid orders",
            delta_color="off",
        )
        kpi2.metric(
            label="BNPL Installment Adoption",
            value=f"{kpis['bnpl_order_adoption_pct']:.1f}%",
            delta=f"{kpis['bnpl_gpv_share_pct']:.1f}% share of total GPV",
            delta_color="off",
        )
        kpi3.metric(
            label="Avg Delivery Review Score",
            value=f"{kpis['avg_review_score']:.2f} / 5.00",
            delta=f"{kpis['on_time_sla_pct']:.1f}% on-time SLA",
            delta_color="off",
        )
    except Exception as exc:
        st.warning(f"Could not load live KPI bar from Neon: {exc}")

    st.divider()

    # Sidebar: Sample Questions + Data Dictionary
    with st.sidebar:
        st.header("💡 Sample Business Questions")
        st.caption("Click any prompt to query the Gold Mart layer:")
        for idx, sample_q in enumerate(SAMPLE_QUESTIONS):
            if st.button(sample_q, key=f"sample_q_{idx}", width="stretch"):
                st.session_state["pending_question"] = sample_q

        st.divider()
        with st.expander("📚 Data Dictionary (dbt schema.yml)", expanded=False):
            for model in marts_models:
                st.markdown(f"**`marts.{model['name']}`**")
                st.caption(" ".join(str(model.get("description", "")).split()))
                cols_df = pd.DataFrame(
                    [
                        {
                            "Column": c.get("name", ""),
                            "Description": " ".join(str(c.get("description", "")).split()),
                        }
                        for c in (model.get("columns", []) or [])
                    ]
                )
                st.dataframe(cols_df, width="stretch", hide_index=True)

        if st.button("Clear Chat History", width="stretch"):
            st.session_state["messages"] = []
            st.rerun()

    # Chat State
    if "messages" not in st.session_state:
        st.session_state["messages"] = []

    for msg in st.session_state["messages"]:
        with st.chat_message(msg["role"]):
            if msg["role"] == "user":
                st.markdown(msg["content"])
            elif msg.get("error"):
                st.error(msg["error"])
            else:
                render_assistant_result(msg["payload"])

    user_prompt = st.chat_input("Ask a business question about BNPL adoption, AOV, delivery SLAs, or RFM cohorts...")
    if not user_prompt and st.session_state.get("pending_question"):
        user_prompt = st.session_state.pop("pending_question")

    if user_prompt:
        st.session_state["messages"].append({"role": "user", "content": user_prompt})
        with st.chat_message("user"):
            st.markdown(user_prompt)

        with st.chat_message("assistant"):
            if not gemini_api_key:
                err_msg = "Missing `GEMINI_API_KEY`. Add it to `.env` or Streamlit Cloud Secrets to enable Ask Data AI."
                st.error(err_msg)
                st.session_state["messages"].append({"role": "assistant", "error": err_msg})
            else:
                with st.spinner("Translating question into validated SQL and querying Neon..."):
                    try:
                        result_payload = run_text_to_sql_pipeline(
                            question=user_prompt,
                            schema_context=schema_context,
                            gemini_api_key=gemini_api_key,
                            database_url=database_url,
                        )
                        render_assistant_result(result_payload)
                        st.session_state["messages"].append(
                            {"role": "assistant", "payload": result_payload}
                        )
                    except SQLValidationError as sec_err:
                        err_msg = f"🛡️ Read-Only Guardrail Blocked Query: {sec_err}"
                        st.error(err_msg)
                        st.session_state["messages"].append({"role": "assistant", "error": err_msg})
                    except Exception as exc:
                        err_msg = f"Unable to complete query: {exc}"
                        st.error(err_msg)
                        st.session_state["messages"].append({"role": "assistant", "error": err_msg})


if __name__ == "__main__":
    main()
