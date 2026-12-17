"""Run the versioned Snowflake SQL in snowflake/sql/ for one environment.

Fills {{database}}, {{lake}} and {{env}}, runs each statement as the environment's LOADER
role, and writes every COPY INTO file result to AUDIT.LOAD_LOG (so "loaded 0 rows the
second time" is provable from a table, not a screenshot).

Usage:
  python scripts/snowflake_sql.py --env dev                      # 01, 02, 03 in order
  python scripts/snowflake_sql.py --env dev --file 03_copy_into_raw.sql
  python scripts/snowflake_sql.py --env dev --dry-run            # print the SQL only

Login: key-pair as SVC_AIRFLOW. Env: SNOWFLAKE_ACCOUNT (orgname-account),
SNOWFLAKE_PRIVATE_KEY_FILE (default ~/.snowflake/svc_airflow.p8).
"""

from __future__ import annotations

import argparse
import os
import re
import sys
import uuid
from pathlib import Path

SQL_DIR = Path(__file__).resolve().parent.parent / "snowflake" / "sql"
ENVS = {
    "dev": {"database": "S2C_DEV", "lake": "sts2cdev"},
    "test": {"database": "S2C_TEST", "lake": "sts2ctest"},
    "prod": {"database": "S2C", "lake": "sts2cprod"},
}

LOAD_LOG_DDL = """
create table if not exists {database}.audit.load_log (
    run_id varchar, script varchar, target_table varchar, file_name varchar,
    status varchar, rows_parsed number, rows_loaded number, first_error varchar,
    logged_at timestamp_ltz default current_timestamp()
)"""


def render(sql: str, env: str) -> str:
    values = {
        **ENVS[env],
        "env": env,
        "ENV": env.upper(),
    }  # ENV for quoted names (integrations)
    out = re.sub(r"\{\{\s*(\w+)\s*\}\}", lambda m: values[m.group(1)], sql)
    if "{{" in out:
        raise ValueError("unfilled placeholder left in SQL")
    return out


def statements(sql: str) -> list[str]:
    """Split on ';' at line ends, dropping comment-only chunks (the files use no ';' inside strings)."""
    parts = [p.strip() for p in re.split(r";\s*(?:\n|$)", sql)]
    code = lambda p: "\n".join(
        line for line in p.splitlines() if not line.strip().startswith("--")
    ).strip()
    return [p for p in parts if code(p)]


def keep_latest_load_sql(table: str) -> str:
    """Delete older loads of a file, keeping the newest one per _file_name.

    Snowflake's load history is keyed on file name + ETag. When ADF re-runs a day it rewrites the
    same file in raw/ (new ETag), so COPY loads it again. Keeping only the latest load per file
    makes RAW idempotent: one copy of every file, and a corrected re-delivery replaces the old one.
    """
    return (
        f"delete from {table} t using ("
        f"select _file_name, max(_loaded_at) as latest from {table} group by _file_name) x "
        "where t._file_name = x._file_name and t._loaded_at < x.latest"
    )


def copy_target(stmt: str) -> str | None:
    m = re.match(r"(?:--[^\n]*\n|\s)*copy\s+into\s+([\w.]+)", stmt, re.IGNORECASE)
    return m.group(1) if m else None


def connect(env: str):
    import snowflake.connector

    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user="SVC_AIRFLOW",
        authenticator="SNOWFLAKE_JWT",
        private_key_file=os.environ.get(
            "SNOWFLAKE_PRIVATE_KEY_FILE",
            str(Path.home() / ".snowflake" / "svc_airflow.p8"),
        ),
        role=f"LOADER_{env.upper()}",
        warehouse="WH_S2C_XS",
        database=ENVS[env]["database"],
        login_timeout=60,
        enable_server_session_keep_alive_auto_detection=False,
    )


def run(env: str, files: list[Path], dry_run: bool) -> int:
    run_id = os.environ.get("AIRFLOW_CTX_DAG_RUN_ID") or str(uuid.uuid4())
    if dry_run:
        for f in files:
            print(f"-- {f.name}\n{render(f.read_text(), env)}")
        return 0
    database = ENVS[env]["database"]
    total_loaded = 0
    with connect(env) as con:
        cur = con.cursor()
        cur.execute(LOAD_LOG_DDL.format(database=database))
        for f in files:
            for stmt in statements(render(f.read_text(), env)):
                cur.execute(stmt)
                target = copy_target(stmt)
                if not target:
                    continue
                # COPY returns one row per file; "Copy executed with 0 files processed." when none are new.
                cols = [c[0].lower() for c in cur.description]
                rows = [dict(zip(cols, r, strict=False)) for r in cur.fetchall()]
                files_loaded = [r for r in rows if "file" in r]
                for r in files_loaded:
                    cur.execute(
                        f"insert into {database}.audit.load_log (run_id, script, target_table, file_name, status,"
                        " rows_parsed, rows_loaded, first_error) values (%s, %s, %s, %s, %s, %s, %s, %s)",
                        (
                            run_id,
                            f.name,
                            target,
                            r["file"],
                            r.get("status"),
                            r.get("rows_parsed"),
                            r.get("rows_loaded"),
                            r.get("first_error"),
                        ),
                    )
                loaded = sum(r.get("rows_loaded") or 0 for r in files_loaded)
                total_loaded += loaded
                replaced = 0
                if files_loaded:
                    cur.execute(keep_latest_load_sql(target))
                    replaced = cur.rowcount or 0
                print(
                    f"{target}: {len(files_loaded)} new file(s), {loaded} rows"
                    + (f", {replaced} rows of older loads removed" if replaced else "")
                )
    print(f"run {run_id}: {total_loaded} rows loaded in {database}")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--env", choices=ENVS, required=True)
    ap.add_argument(
        "--file", action="append", help="one script in snowflake/sql/ (repeatable)"
    )
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)
    files = (
        [SQL_DIR / f for f in args.file]
        if args.file
        else sorted(SQL_DIR.glob("[0-9][0-9]_*.sql"))
    )
    return run(args.env, files, args.dry_run)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
