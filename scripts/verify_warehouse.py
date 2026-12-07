"""Verify Neon PostgreSQL table row counts, schemas, and RFM segment distribution."""

from __future__ import annotations

import os
from pathlib import Path

import psycopg2
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent


def verify() -> None:
    load_dotenv(BASE_DIR / ".env", encoding="utf-8-sig")
    database_url = os.getenv("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is not set.")

    with psycopg2.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT table_schema, table_name, table_type
                FROM information_schema.tables
                WHERE table_schema IN ('raw', 'staging', 'marts')
                ORDER BY
                    CASE table_schema WHEN 'raw' THEN 1 WHEN 'staging' THEN 2 ELSE 3 END,
                    table_name;
                """
            )
            tables = cur.fetchall()
            for schema, name, table_type in tables:
                cur.execute(f"SELECT COUNT(*) FROM {schema}.{name};")
                cnt = cur.fetchone()[0]
                print(f"{schema}.{name:<38} ({table_type:<10}) {cnt:>10,} rows")

            print("\nRFM Segment Distribution (marts.dim_customers):")
            cur.execute(
                """
                SELECT rfm_segment, COUNT(*) AS customers
                FROM marts.dim_customers
                GROUP BY rfm_segment
                ORDER BY customers DESC;
                """
            )
            for seg, cnt in cur.fetchall():
                print(f"  {seg:<22} {cnt:>8,}")

            cur.execute("SELECT pg_size_pretty(pg_database_size(current_database()));")
            print(f"\nNeon database size: {cur.fetchone()[0]}")


if __name__ == "__main__":
    verify()
