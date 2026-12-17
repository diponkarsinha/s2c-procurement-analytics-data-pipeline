"""Phase 2 tuning test: does ordering the big spend fact by date make dashboard queries faster?

1. Copies MART_PHASE1.FCT_SPEND into a transient PERF schema, multiplied to ~10M rows, with order
   dates spread over three years and rows in random order (the worst case for pruning).
2. Builds a second copy of the same rows sorted by order_date (what a cluster key would give,
   without paying for background Automatic Clustering).
3. Runs three report queries on both tables, result cache off, and prints elapsed time,
   partitions scanned / total and bytes scanned from INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION.
4. Lists the slowest real queries of the last 6 days in the database (where to look first).
5. Drops the PERF schema (unless --keep).

Usage: python scripts/perf_test.py --env dev [--rows 10000000] [--keep]
Cost on X-Small: a few minutes of warehouse time (about 0.1 to 0.2 credits).
Env: SNOWFLAKE_ACCOUNT, SNOWFLAKE_DBT_KEY_FILE (as scripts/kpi_checks.py).
"""

from __future__ import annotations

import argparse
import json
import sys

from kpi_checks import connect

RANDOM = "perf.fct_spend_10m_random"
SORTED = "perf.fct_spend_10m_by_date"

# Report queries the Power BI pages send (KPI 02 shape), from narrow to wide.
QUERIES = {
    "one_month_one_company": """
        select order_month, company_code, sum(net_value_eur), count_if(is_maverick)
        from {t} where order_date between '2026-10-01' and '2026-10-31' and company_code = '1000'
        group by 1, 2""",
    "last_3_months": """
        select order_month, company_code, sum(net_value_eur) as spend,
               div0(sum(iff(is_maverick, net_value_eur, 0)), sum(net_value_eur)) as maverick_pct
        from {t} where order_date >= '2026-09-01' and not is_deleted
        group by 1, 2 order by 1, 2""",
    "all_history": """
        select order_month, company_code, sum(net_value_eur) as spend
        from {t} where not is_deleted group by 1, 2""",
}


def run(cur, sql: str) -> str:
    cur.execute(sql)
    cur.fetchall()
    return cur.sfqid


def metrics(cur, qid: str) -> dict:
    """Elapsed time from session history; pruning and bytes from the Query Profile operators."""
    cur.execute(
        """select total_elapsed_time
           from table(information_schema.query_history_by_session(result_limit => 200))
           where query_id = %s""",
        (qid,),
    )
    ms = cur.fetchone()[0]
    cur.execute(
        """select operator_statistics:pruning:partitions_scanned::int,
                  operator_statistics:pruning:partitions_total::int,
                  operator_statistics:io:bytes_scanned::int
           from table(get_query_operator_stats(%s))
           where operator_type = 'TableScan'""",
        (qid,),
    )
    scan = cur.fetchone()
    if scan is None:  # CTAS reads through a different operator in some plans
        return {"ms": ms}
    scanned, total, size = scan
    return {
        "ms": ms,
        "partitions": f"{scanned}/{total}",
        "mb": round((size or 0) / 1e6, 1),
    }


def build(cur, rows: int) -> None:
    cur.execute("select count(*) from mart_phase1.fct_spend")
    base = cur.fetchone()[0]
    copies = -(-rows // base)  # ceil
    print(f"fct_spend has {base} rows; x{copies} copies = {base * copies:,} rows")
    cur.execute(
        "create transient schema if not exists perf data_retention_time_in_days = 0"
    )
    t = run(
        cur,
        f"""create or replace transient table {RANDOM} as
        select f.* exclude (order_date, order_month),
               -- random() in the select list is drawn per row (inside a LATERAL subquery it was
               -- drawn once, so every row got the same date)
               dateadd(day, uniform(0, 1095, random()), '2023-12-01'::date) as order_date,
               date_trunc('month', order_date)::date as order_month
        from mart_phase1.fct_spend as f,
             table(generator(rowcount => {copies})) as g
        order by random()""",
    )
    print("build random:", metrics(cur, t))
    t = run(
        cur,
        f"create or replace transient table {SORTED} as select * from {RANDOM} order by order_date",
    )
    print("build sorted:", metrics(cur, t))


def clustering(cur, table: str) -> dict:
    cur.execute(
        "select system$clustering_information(%s, '(order_date)')", (table.upper(),)
    )
    info = json.loads(cur.fetchone()[0])
    return {
        k: info[k]
        for k in ("total_partition_count", "average_overlaps", "average_depth")
    }


def slowest(cur, database: str) -> None:
    cur.execute(
        """select query_type, total_elapsed_time, query_id,
                  left(regexp_replace(query_text, '\\\\s+', ' '), 90)
           from table(information_schema.query_history(
                end_time_range_start => dateadd(day, -6, current_timestamp()),
                result_limit => 10000))
           where database_name = %s and execution_status = 'SUCCESS'
             and coalesce(query_tag, '') <> 's2c-perf'
           order by total_elapsed_time desc limit 5""",
        (database,),
    )
    print("\nslowest queries in the last 6 days:")
    for qtype, ms, qid, text in cur.fetchall():
        print(f"  {ms:>7} ms  {qtype:<14} {qid}  {text}")


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--env", default="dev", choices=["dev", "test"])
    ap.add_argument("--rows", type=int, default=10_000_000)
    ap.add_argument("--keep", action="store_true")
    args = ap.parse_args(argv)

    con = connect(args.env)
    cur = con.cursor()
    try:
        cur.execute(
            "alter session set use_cached_result = false, query_tag = 's2c-perf'"
        )
        build(cur, args.rows)
        for table in (RANDOM, SORTED):
            print(f"\n{table}: clustering on order_date {clustering(cur, table)}")
            for name, sql in QUERIES.items():
                runs = [metrics(cur, run(cur, sql.format(t=table))) for _ in range(2)]
                print(f"  {name:<22} run1 {runs[0]}  run2 {runs[1]}")
        cur.execute("select current_database()")
        slowest(cur, cur.fetchone()[0])
    finally:
        if not args.keep:
            cur.execute("drop schema if exists perf")
            print("\ndropped schema perf")
        con.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
