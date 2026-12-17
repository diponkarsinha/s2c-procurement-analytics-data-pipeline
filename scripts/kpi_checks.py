"""Prove the Phase 1 KPIs without Power BI: run every query in sql/checks/ and compare.

Each check recomputes one KPI from STAGING by a separate route and returns one row per
month x company code with a status column (OK or DIFF). This script fails (exit 1) when
any row is DIFF, or when a check returns no rows at all (an empty mart proves nothing).

Usage:
  python scripts/kpi_checks.py --env dev
  python scripts/kpi_checks.py --env dev --only kpi_11   # one check
  python scripts/kpi_checks.py --env dev --dry-run       # list the checks only

Login: key-pair as SVC_DBT with TRANSFORMER_<ENV> (it reads STAGING and MART_PHASE1).
Env: SNOWFLAKE_ACCOUNT, SNOWFLAKE_DBT_KEY_FILE (default ~/.snowflake/svc_dbt.p8).
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

CHECK_DIR = Path(__file__).resolve().parent.parent / "sql" / "checks"
DATABASES = {"dev": "S2C_DEV", "test": "S2C_TEST", "prod": "S2C"}


def check_files(only: str | None = None) -> list[Path]:
    files = sorted(CHECK_DIR.glob("kpi_*.sql"))
    return [f for f in files if only is None or f.stem.startswith(only)]


def summarize(rows: list[dict]) -> tuple[int, int]:
    """Return (rows checked, rows with status DIFF)."""
    return len(rows), sum(1 for r in rows if r.get("status") != "OK")


def verdict(name: str, checked: int, diffs: int) -> tuple[bool, str]:
    if checked == 0:
        return False, f"{name}: FAIL, no rows (mart or staging empty)"
    if diffs:
        return False, f"{name}: FAIL, {diffs} of {checked} month x company rows differ"
    return True, f"{name}: OK, {checked} month x company rows match"


def connect(env: str):
    import snowflake.connector

    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user="SVC_DBT",
        authenticator="SNOWFLAKE_JWT",
        private_key_file=os.environ.get(
            "SNOWFLAKE_DBT_KEY_FILE", str(Path.home() / ".snowflake" / "svc_dbt.p8")
        ),
        role=f"TRANSFORMER_{env.upper()}",
        warehouse="WH_S2C_XS",
        database=DATABASES[env],
        login_timeout=60,
    )


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--env", choices=DATABASES, required=True)
    ap.add_argument("--only", help="run checks whose file name starts with this")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    files = check_files(args.only)
    if not files:
        print("no check files matched")
        return 1
    if args.dry_run:
        print("\n".join(f.name for f in files))
        return 0

    all_ok = True
    with connect(args.env) as con:
        cur = con.cursor()
        for f in files:
            cur.execute(f.read_text())
            cols = [c[0].lower() for c in cur.description]
            rows = [dict(zip(cols, r, strict=True)) for r in cur.fetchall()]
            ok, line = verdict(f.stem, *summarize(rows))
            print(line)
            for r in rows:
                if r.get("status") != "OK":
                    print("   ", {k: v for k, v in r.items()})
            all_ok &= ok
    print("all KPI checks passed" if all_ok else "KPI checks FAILED")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
