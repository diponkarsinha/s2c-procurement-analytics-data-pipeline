# Build progress

Read this at the start of every session; update it when a step changes status.
Status values: `todo`, `in-progress`, `waiting-merge #PR`, `done YYYY-MM-DD`, `broken: <error line>`, `needs-you: <what>`.

| Step | Card | Status | Proof (one line of real output) |
|---|---|---|---|
| P1·01 GitHub | #6 | done | PRs #1–#17 merged |
| P1·02 Dev container | #7 | done 2026-12-17 | after rebuild: Terraform v1.17.3, TFLint 0.66.0, az logged in |
| P1·03 Azure + Terraform | #8 | done 2026-12-17 | dev apply: 4 added; re-plan: No changes |
| P1·04 CI/CD + environments | #9 | done | identity gh-s2c-terraform (4 OIDC subjects), envs dev/test/prod, pre-commit all passed |
| P1·05 Azure foundation | #10 | done | dev apply: 13 added (Key Vault, Log Analytics, action group, lake with 4 containers, lifecycle, diagnostics) |
| P1·06 Sources + ingestion | #11 | done 2026-12-17 | ADF dev runs: good delivery → raw (12 files), broken delivery → quarantine + reason.json; 7 contracts pass; SQL mock + watermark copy merged (#29–#31) |
| P1·07 Snowflake | #12 | done 2026-12-17 | apply: 81 added, re-plan No changes; COPY INTO dev 9496 rows, second run 0 rows; dev session cannot write to prod |
| P1·08 dbt | #13 | done 2026-12-17 | dev and CI: `PASS=105 WARN=5 ERROR=0`; second build same counts; 3 contracts quarantined |
| P1·09 Airflow | #14 | done 2026-12-17 | merged #41; `airflow dags test s2c_daily 2026-11-01`: state=success, 127 rows loaded, dbt `PASS=109 WARN=5 ERROR=0` |
| P1·10 Power BI spec + go live | #15 | done | spec + KPI checks merged #40; nights 1–7 green; FX bug fixed (#46); prod go-live 2026-12-17: prod apply approved, night 2026-10-31 `success` (10,398 rows, dbt PASS=193 ERROR=0), later deliveries loaded and built (PASS=190 ERROR=0), 133 DQ tests 0 errors, all 11 KPI checks OK in prod; prod week 2026-10-31 to 2026-11-04 (with 10-26 and 10-30): nights 11-01 to 11-04 each 8 tasks `success`, 76/80/73/83 rows loaded, dbt `PASS=190 WARN=11 ERROR=0`, then `all KPI checks passed` |
| P2 Ariba sourcing files + MART_PHASE2 | new cards | done 2026-12-17 | dev: COPY INTO 582 rows (events, 3 request pages, 578 approvals); `dbt build` `PASS=155 WARN=8 ERROR=0`, second build same; `kpi_checks.py`: 8 of 8 KPIs match (04: 93 rows, 05: 93, 08: 137, 10: 45) |
| P2 mock Ariba API (Functions) + ADF REST pagination | new card | done 2026-12-17 | dev: `curl` page 1, 3 = 100 rows, page 4 = 0, page 0 = 400, no key = 401; `pl_pull_ariba_api` Succeeded, 4 pages → 1 file, 300 unique requests; COPY `4 rows loaded`; `stg_ariba__requests` 300 rows from the API file |
| P2 Snowflake tuning (10M rows) | new card | done 2026-12-17 | `perf_test.py` 10,003,323 rows: sorted by date scans 1/8 partitions (2.1 MB) vs 8/8 (40.6 MB), no cluster key (no time gain at this size); slowest query = fct_spend MERGE, compile 93%: watermarks read once, avg 4,873 → 2,333 ms, same `HASH_AGG` |
| P3 weekly batch (ESG JSON, savings Excel → Parquet) + MART_PHASE3 | new cards | done 2026-12-17 | dev: converter `63 rows, 2 skipped, 0 rejected`; COPY `64 rows loaded`; `dbt build` `PASS=181 WARN=11 ERROR=0`; `kpi_checks.py` 11 of 11 match (06: 51 rows, 07: 55, 09: 55) |
| P3 risk stream (Snowpipe, stream, task, Snowpark merge) | new card | done 2026-12-17 | dev and test objects created; scenario test passed; live Event Hubs run 2026-12-17: 100 events (v1 39, v2 26, v3 35) → Capture → Snowpipe 100 rows → merge 75 into RISK_CURRENT, second call 0; hub deleted after; bootstrap steps 5–7 run 2026-12-17; prod objects added (Terraform 7 added, `04_risk_stream.sql`); task resumed in dev/test/prod and ran (`SKIPPED` with no new rows), then suspended to save cloud-services credits until the next stream test; KPI 07 OK in prod (50 rows) |
| P3 security: masking, row access by region, PII tag, cost view | new card | done 2026-12-17 (cost view built in dev after bootstrap step 6: `PASS=4`, daily credits per warehouse) | dev: `security_checks.py` 8 of 8 OK (REPORTER sees `****6209`; EMEA 1000, 2000; AMER 3000, 4000; APAC 5000; regions add up); `dbt build` `PASS=190 WARN=11 ERROR=0` |
| P3 Iceberg history, private endpoint | new card | Iceberg: done 2026-12-17 in dev (external volume `EV_S2C_DEV` on the lake's `iceberg/` container); private endpoint: skipped (about 7 EUR/month, over the budget) | `dbt build --select history --vars '{enable_iceberg: true}'`: `PASS=8 ERROR=0`, 208 rows; re-run keeps 208 rows / 208 versions; Parquet data and Iceberg metadata files in `sts2cdev/iceberg/` |
