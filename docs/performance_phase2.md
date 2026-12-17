# Phase 2 performance: 10M-row test and the slowest query

Measured on 2026-12-17 in `S2C_DEV`, warehouse `WH_S2C_XS` (X-Small), result cache off
(`USE_CACHED_RESULT = FALSE`). Re-run with `python scripts/perf_test.py --env dev`.

## 1. Does a date cluster key pay off on the spend fact?

`scripts/perf_test.py` copies `MART_PHASE1.FCT_SPEND` (3,531 rows) 2,833 times = **10,003,323 rows**,
with order dates spread over Dec 2023 to Nov 2026, in two layouts:

- `random`: rows in random order (the worst case: every micro-partition holds every month);
- `by_date`: the same rows sorted by `order_date` (what a cluster key gives, without paying for
  Automatic Clustering).

`SYSTEM$CLUSTERING_INFORMATION(..., '(order_date)')`:

| Layout | Micro-partitions | Average overlaps | Average depth |
|---|---|---|---|
| random | 8 | 7.0 | 8.0 |
| by_date | 8 | 0.0 | 1.0 |

Report queries (KPI 02 shape), two runs each. Partitions and MB from the Query Profile `TableScan`
operator (`GET_QUERY_OPERATOR_STATS`):

| Query | Layout | Partitions scanned | MB scanned | Elapsed run 1 / run 2 (ms) |
|---|---|---|---|---|
| one month, one company | random | 8 / 8 | 40.6 | 93 / 296 |
| one month, one company | by_date | **1 / 8** | **2.1** | 194 / 60 |
| last 3 months | random | 8 / 8 | 42.1 | 230 / 109 |
| last 3 months | by_date | **1 / 8** | **3.7** | 75 / 217 |
| all history | random | 8 / 8 | 26.6 | 168 / 87 |
| all history | by_date | 8 / 8 | 26.4 | 90 / 88 |

What it shows:

- Sorting by date cuts the data read by a date-filtered report by **90 to 95%** (8 partitions to 1).
- Elapsed time does not move: every query is under 0.3 s and the differences are noise. At 10M rows
  the whole table is only 8 micro-partitions (~220 MB), which an X-Small reads in a blink.
- A query without a date filter gains nothing, as expected.

**Decision: no cluster key on `fct_spend` now.** Automatic Clustering is a background service billed in
credits; here it would buy no visible speed. The real table also stays naturally ordered by date,
because the MERGE adds each day's new lines at the end. Revisit when `SYSTEM$CLUSTERING_INFORMATION`
shows an average depth well above 1 on a table with hundreds of partitions, and a date-filtered
report scans most of them.

## 2. The slowest real query

The slowest successful query in `S2C_DEV` over the last 6 days (`INFORMATION_SCHEMA.QUERY_HISTORY`)
was the dbt MERGE into `MART_PHASE1.FCT_SPEND`: **3,459 ms**. Its profile:

| Part | ms |
|---|---|
| Compilation | 3,203 (93%) |
| Execution | 256 |

Execution was fine: the incremental filter sent 14 rows into the MERGE (lines on a carried-forward
FX rate). The time went into **compiling**. The model read the target table three times inside the
statement (`max(loaded_at)` once, `max(built_at)` twice). `FCT_SPEND` has the row access policy
`RAP_COMPANY_REGION`, so each of those reads became a `DynamicSecureView` with the policy's lookups,
and Snowflake compiled the policy once per read.

**Fix:** read both watermarks once, before the MERGE (`run_query` in the model), and pass them in as
timestamp literals. Same logic, same rows.

| `dbt run -s fct_spend` (3 runs each) | Total ms | Compile ms | Execute ms |
|---|---|---|---|
| Before | 6,493 / 3,185 / 4,942 (avg 4,873) | 5,703 / 2,889 / 4,618 (avg 4,403) | 790 / 296 / 324 |
| After | 2,754 / 2,493 / 1,752 (avg 2,333) | 2,492 / 2,171 / 1,502 (avg 2,055) | 262 / 322 / 250 |

About **52% less time per run**. Compile time varies run to run, so read this as a trend from three
runs, not an exact figure. Same result proven: `count(*)` 3,531 and `HASH_AGG(* EXCLUDE (built_at))`
`-3377581567016703183` before and after; `dbt build -s fct_spend+` `PASS=46 ERROR=0`.

## 3. Cost of this test

The 10M-row test ran in 29 s end to end; the whole session (trial runs, 10M run, 6 dbt runs, checks)
fitted in a few minutes of X-Small time, well under 0.2 credits. The `PERF` schema is transient
(no Fail-safe storage) and dropped at the end of the script.

## Interview notes

- *Why not just add `cluster_by`?* Clustering is paid twice: in credits for re-clustering and in
  storage churn. Measure pruning first; here the date order already comes for free from the load.
- *Why was a 14-row MERGE slow?* Compile time, not data. Policies and secure views are expanded at
  compile time, once per reference: fewer references to a protected table means a cheaper plan.
