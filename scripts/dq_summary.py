"""Summarise the latest dbt run's data-quality results from AUDIT.DQ_RESULTS.

Fails (exit 1) when the run logged no results (the logging itself is broken) or when an
error-severity rule failed. Warn rules are printed and counted, not failed.

Usage: python scripts/dq_summary.py --env dev [--max-age-hours 3]
Login: key-pair as SVC_DBT (owner of the table), role TRANSFORMER_<ENV>.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

DATABASES = {"dev": "S2C_DEV", "test": "S2C_TEST", "prod": "S2C"}

LATEST_RUN = """
with latest as (
    select run_id from {db}.audit.dq_results
    where checked_at >= dateadd(hour, -%(hours)s, current_timestamp())
    order by checked_at desc limit 1
)
select r.rule_id, r.severity, r.status, coalesce(r.failed_rows, 0), r.reason
from {db}.audit.dq_results r join latest using (run_id)
order by r.status = 'pass', r.severity, r.rule_id
"""


def evaluate(rows: list[tuple]) -> tuple[int, list[str]]:
    """Return (exit code, report lines) for (rule_id, severity, status, failed_rows, reason) rows."""
    if not rows:
        return 1, [
            "no DQ results logged by the latest dbt run: the on-run-end hook did not write"
        ]
    report, errors = [], 0
    for rule_id, severity, status, failed, reason in rows:
        report.append(
            f"{status:5} {severity:5} {rule_id:28} {failed:>6} rows  {reason or ''}".rstrip()
        )
        if severity == "error" and status in ("fail", "error"):
            errors += 1
    warns = sum(1 for r in rows if r[1] == "warn" and r[2] == "warn")
    report.append(f"{len(rows)} tests, {warns} warnings, {errors} error-level failures")
    return (1 if errors else 0), report


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--env", choices=DATABASES, required=True)
    ap.add_argument("--max-age-hours", type=int, default=3)
    args = ap.parse_args(argv)

    import snowflake.connector

    con = snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user="SVC_DBT",
        authenticator="SNOWFLAKE_JWT",
        private_key_file=os.environ.get(
            "SNOWFLAKE_DBT_KEY_FILE", str(Path.home() / ".snowflake" / "svc_dbt.p8")
        ),
        role=f"TRANSFORMER_{args.env.upper()}",
        warehouse="WH_S2C_XS",
        login_timeout=60,
        enable_server_session_keep_alive_auto_detection=False,
    )
    with con:
        rows = (
            con.cursor()
            .execute(
                LATEST_RUN.format(db=DATABASES[args.env]), {"hours": args.max_age_hours}
            )
            .fetchall()
        )
    code, report = evaluate(rows)
    print("\n".join(report))
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
