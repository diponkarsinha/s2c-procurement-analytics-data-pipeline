# Deliveries 2026-11-02 to 2026-11-07 (dev): nights 2 to 7

Run on 2026-12-17. One `daily_delivery` run in the source repo (manual, start date 20261102, 6 days) put six daily deltas in landing/. Goods receipts: `merge: 273 inserted, 32 updated`. Then `airflow dags test s2c_daily <date>` ran once per night in the local Airflow, in date order.

| Night | DAG state | Rows loaded (COPY INTO, all RAW tables) | dbt build | Snapshot |
|---|---|---|---|---|
| 2026-11-02 | success | 385 (305 of them goods receipts: the watermark copy took all six days of the upsert at once) | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |
| 2026-11-03 | success | 73 | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |
| 2026-11-04 | success | 83 | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |
| 2026-11-05 | success | 78 | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |
| 2026-11-06 | success | 68 | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |
| 2026-11-07 | success | 73 | `PASS=109 WARN=5 ERROR=0` | `SUCCESS 2` |

Each night: wait for `_SUCCESS` → ADF ingest → ADF SQL copy → COPY INTO → dbt build → DQ results → ADF archive. dbt took about 30 to 35 seconds a night on WH_S2C_XS.

## What the week found

After night 7, `kpi_checks.py --env dev` failed: `kpi_01_spend_under_contract: FAIL, 5 of 55 rows differ` (also KPI 02). Total spend in EUR differed, but contract spend matched.

Cause: `fct_spend` is incremental on `loaded_at`. Each night re-delivers the month's FX rate. The older November lines kept the EUR value from the rate they were first built with.

Fix (PR #46): the incremental filter also re-processes lines whose month has a newer FX row, or whose contract changed since the last build. After the fix:

- `dbt build`: `PASS=110 WARN=5 ERROR=0`
- second build: same counts
- `kpi_checks.py`: `all KPI checks passed` (55 rows for each of KPIs 01, 02, 03 and 11)

The warn-level tests (5) are the same every night. They are known data issues the rules flag on purpose (for example `sup_vat_shared`); rows are kept and stored in `AUDIT.DQ_RESULTS`.

The snapshot follow-up from night 1 is also done in PR #46: `strategy: timestamp` on the SAP change date, so history is dated by the source, not by the run.
