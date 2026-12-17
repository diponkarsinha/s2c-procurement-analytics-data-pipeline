"""Prove the data protection in dev by logging in as each reporter role and looking at the data.

Checks (dev only: SVC_DBT holds the dev reporter roles for exactly this test, never test or prod):
  1. masking:    REPORTER_DEV sees the IBAN in MART_PHASE1.DIM_SUPPLIER as ****1234; TRANSFORMER_DEV
                 sees the real value.
  2. row access: REPORTER_DEV (ALL) sees every company code in FCT_SPEND; REPORTER_EMEA_DEV only the
                 EMEA ones, and so on; the regions together add up to the whole spend.
  3. deny by default: a role that is in no mapping row sees no rows (checked through the mapping).

Usage: python scripts/security_checks.py   (exit 1 on any failure)
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

DATABASE = "S2C_DEV"
REGIONS = ("EMEA", "AMER", "APAC")
MASKED = re.compile(r"^\*{4}.{0,4}$")


def connect(role: str):
    import snowflake.connector

    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user="SVC_DBT",
        authenticator="SNOWFLAKE_JWT",
        private_key_file=os.environ.get(
            "SNOWFLAKE_DBT_KEY_FILE", str(Path.home() / ".snowflake" / "svc_dbt.p8")
        ),
        role=role,
        warehouse="WH_S2C_XS",
        database=DATABASE,
        login_timeout=60,
    )


def all_masked(values: list[str | None]) -> bool:
    """Every non-null value looks like ****1234, and there is at least one to judge."""
    present = [v for v in values if v is not None]
    return bool(present) and all(MASKED.match(v) for v in present)


def none_masked(values: list[str | None]) -> bool:
    present = [v for v in values if v is not None]
    return bool(present) and not any(MASKED.match(v) for v in present)


def regions_add_up(
    total: float, by_region: dict[str, float], tolerance: float = 0.01
) -> bool:
    return abs(total - sum(by_region.values())) <= tolerance and all(
        v > 0 for v in by_region.values()
    )


def query(role: str, sql: str) -> list[tuple]:
    with connect(role) as con:
        return con.cursor().execute(sql).fetchall()


def main() -> int:
    results: list[tuple[bool, str]] = []

    iban_sql = (
        "select iban from mart_phase1.dim_supplier where iban is not null limit 50"
    )
    reporter_ibans = [r[0] for r in query("REPORTER_DEV", iban_sql)]
    builder_ibans = [r[0] for r in query("TRANSFORMER_DEV", iban_sql)]
    results.append(
        (
            all_masked(reporter_ibans),
            f"masking: REPORTER_DEV sees {reporter_ibans[:1]} ...",
        )
    )
    results.append(
        (none_masked(builder_ibans), "masking: TRANSFORMER_DEV sees the real IBAN")
    )

    spend_sql = (
        "select company_code, sum(net_value_eur) from mart_phase1.fct_spend group by 1"
    )
    everything = dict(query("REPORTER_DEV", spend_sql))
    region_of = dict(
        query(
            "TRANSFORMER_DEV",
            "select company_code, region from governance.company_codes",
        )
    )
    total = float(sum(everything.values()))
    results.append(
        (
            set(everything) == set(region_of),
            f"row access: REPORTER_DEV sees {sorted(everything)}",
        )
    )

    by_region: dict[str, float] = {}
    for region in REGIONS:
        seen = dict(query(f"REPORTER_{region}_DEV", spend_sql))
        wanted = {c for c, r in region_of.items() if r == region}
        by_region[region] = float(sum(seen.values()))
        results.append(
            (
                set(seen) == wanted,
                f"row access: REPORTER_{region}_DEV sees {sorted(seen)}, expected {sorted(wanted)}",
            )
        )
    results.append(
        (
            regions_add_up(total, by_region),
            f"row access: regions add up to the total {total:,.2f} EUR",
        )
    )

    unmapped = query(
        "TRANSFORMER_DEV",
        "select count(*) from governance.region_access where role_base || '_DEV' = 'LOADER_DEV'",
    )[0][0]
    results.append(
        (
            unmapped == 0,
            "deny by default: LOADER_DEV has no mapping row, so it would see no spend",
        )
    )

    for ok, line in results:
        print(("OK   " if ok else "FAIL ") + line)
    failed = sum(not ok for ok, _ in results)
    print(
        "all security checks passed"
        if not failed
        else f"{failed} security check(s) FAILED"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
