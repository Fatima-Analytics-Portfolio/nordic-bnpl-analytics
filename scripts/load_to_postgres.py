"""Ingest all 9 raw Olist CSV files into the Neon PostgreSQL `raw` schema.

Uses `psycopg2` `COPY ... FROM STDIN WITH (FORMAT CSV, HEADER TRUE)` for
fast bulk loading within Neon's 500 MB free-tier storage budget.
"""

from __future__ import annotations

import os
import time
from pathlib import Path

import psycopg2
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
RAW_DATA_DIR = BASE_DIR / "data" / "raw"

# Exact 1:1 Bronze DDL matching the 9 Olist CSV files and docs/02_architecture_erd.md.
# Postal prefixes are stored as VARCHAR(5) to preserve leading zeros.
TABLE_SPECS: list[tuple[str, str, str]] = [
    (
        "olist_orders_dataset.csv",
        "olist_orders_dataset",
        """
        order_id VARCHAR(32),
        customer_id VARCHAR(32),
        order_status VARCHAR(32),
        order_purchase_timestamp TEXT,
        order_approved_at TEXT,
        order_delivered_carrier_date TEXT,
        order_delivered_customer_date TEXT,
        order_estimated_delivery_date TEXT
        """,
    ),
    (
        "olist_customers_dataset.csv",
        "olist_customers_dataset",
        """
        customer_id VARCHAR(32),
        customer_unique_id VARCHAR(32),
        customer_zip_code_prefix VARCHAR(5),
        customer_city VARCHAR(128),
        customer_state VARCHAR(4)
        """,
    ),
    (
        "olist_order_items_dataset.csv",
        "olist_order_items_dataset",
        """
        order_id VARCHAR(32),
        order_item_id INTEGER,
        product_id VARCHAR(32),
        seller_id VARCHAR(32),
        shipping_limit_date TEXT,
        price NUMERIC(12, 2),
        freight_value NUMERIC(12, 2)
        """,
    ),
    (
        "olist_order_payments_dataset.csv",
        "olist_order_payments_dataset",
        """
        order_id VARCHAR(32),
        payment_sequential INTEGER,
        payment_type VARCHAR(32),
        payment_installments INTEGER,
        payment_value NUMERIC(12, 2)
        """,
    ),
    (
        "olist_order_reviews_dataset.csv",
        "olist_order_reviews_dataset",
        """
        review_id VARCHAR(32),
        order_id VARCHAR(32),
        review_score INTEGER,
        review_comment_title TEXT,
        review_comment_message TEXT,
        review_creation_date TEXT,
        review_answer_timestamp TEXT
        """,
    ),
    (
        "olist_products_dataset.csv",
        "olist_products_dataset",
        """
        product_id VARCHAR(32),
        product_category_name VARCHAR(128),
        product_name_lenght INTEGER,
        product_description_lenght INTEGER,
        product_photos_qty INTEGER,
        product_weight_g INTEGER,
        product_length_cm INTEGER,
        product_height_cm INTEGER,
        product_width_cm INTEGER
        """,
    ),
    (
        "olist_sellers_dataset.csv",
        "olist_sellers_dataset",
        """
        seller_id VARCHAR(32),
        seller_zip_code_prefix VARCHAR(5),
        seller_city VARCHAR(128),
        seller_state VARCHAR(4)
        """,
    ),
    (
        "olist_geolocation_dataset.csv",
        "olist_geolocation_dataset",
        """
        geolocation_zip_code_prefix VARCHAR(5),
        geolocation_lat DOUBLE PRECISION,
        geolocation_lng DOUBLE PRECISION,
        geolocation_city VARCHAR(128),
        geolocation_state VARCHAR(4)
        """,
    ),
    (
        "product_category_name_translation.csv",
        "product_category_name_translation",
        """
        product_category_name VARCHAR(128),
        product_category_name_english VARCHAR(128)
        """,
    ),
]


def ingest_all() -> None:
    """Create `raw` schema and load all 9 CSVs idempotently."""
    load_dotenv(BASE_DIR / ".env", encoding="utf-8-sig")
    database_url = os.getenv("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is not set in .env or environment.")

    overall_start = time.perf_counter()
    with psycopg2.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute("CREATE SCHEMA IF NOT EXISTS raw;")
            conn.commit()

            total_rows = 0
            for csv_name, table_name, ddl_columns in TABLE_SPECS:
                csv_path = RAW_DATA_DIR / csv_name
                if not csv_path.exists():
                    raise FileNotFoundError(f"Missing raw CSV: {csv_path}")

                t0 = time.perf_counter()
                cur.execute(f"DROP TABLE IF EXISTS raw.{table_name} CASCADE;")
                cur.execute(f"CREATE TABLE raw.{table_name} ({ddl_columns});")

                copy_sql = (
                    f"COPY raw.{table_name} FROM STDIN "
                    "WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', QUOTE '\"', NULL '');"
                )
                # Open with utf-8-sig so any leading UTF-8 BOM (e.g. translation CSV) is stripped cleanly.
                with csv_path.open("r", encoding="utf-8-sig", newline="") as fh:
                    cur.copy_expert(copy_sql, fh)

                cur.execute(f"SELECT COUNT(*) FROM raw.{table_name};")
                row_count = cur.fetchone()[0]
                conn.commit()

                elapsed = time.perf_counter() - t0
                total_rows += row_count
                print(f"Loaded raw.{table_name:<36} {row_count:>10,} rows ({elapsed:.2f}s)")

            cur.execute("SELECT pg_size_pretty(pg_database_size(current_database()));")
            db_size = cur.fetchone()[0]
            total_elapsed = time.perf_counter() - overall_start
            print(f"\nTotal rows loaded: {total_rows:,} in {total_elapsed:.2f}s")
            print(f"Current Neon database size: {db_size}")


if __name__ == "__main__":
    ingest_all()
