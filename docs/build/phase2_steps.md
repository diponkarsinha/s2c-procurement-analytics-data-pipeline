# Phase 2: more sources and a quality level-up

Designed to be easier than Phase 1. Every piece reuses something Phase 1 already built: the same lake folders, ADF pattern, COPY file, dbt layers and DAG. Each step is one small pull request with one check. Start only after P1·10 is done.

| Step | What | Reuses | Check (proof) | Gate |
|---|---|---|---|---|
| P2·01 | Data contracts for Ariba sourcing events (JSON with nested bids) and approvals (CSV) in `contracts/` | Phase 1 contract format | `pytest tests/contracts` validates the sample files against the contracts | – |
| P2·02 | Source repo: generator and sample deliveries for events and approvals, pushed to `landing/ariba/...` | ingest.yml + AzCopy | the ingest run is green, `_SUCCESS` last | – |
| P2·03 | Add the two folders to `pl_ingest_files` (parameter list, no new pipeline) | ADF pattern | the dev pipeline run is Succeeded, the files are in `raw/` | test/prod deploy |
| P2·04 | RAW tables + COPY lines for events (VARIANT, `STRIP_OUTER_ARRAY`) and approvals | `01_raw_tables.sql`, `02_copy_into_raw.sql` | the second COPY loads 0 rows | – |
| P2·05 | Mock Ariba API: Azure Function (Python, Consumption), `GET /requests?page=n`, 100 rows a page, empty page at the end; Terraform with `run_api` flag off by default | Terraform module pattern | `pytest` on the function; `curl .../requests?page=1` returns 100 rows, the last page returns `[]` | apply (cost ≈ 0 on Consumption) |
| P2·06 | ADF `pl_pull_ariba_api`: REST copy with a pagination rule until an empty page, into `raw/ariba/requests/` | ADF + Key Vault | the row count in raw = the API total | test/prod deploy |
| P2·07 | Airflow task `run_adf_pull_api` before `copy_into_raw` | `s2c_daily` | the DAG import test passes; `dags test` is green | – |
| P2·08 | dbt staging: `stg_ariba_events`, `stg_ariba_bids` (FLATTEN), `stg_ariba_requests`, `stg_ariba_approvals` | staging pattern + QUALIFY | `dbt build -s staging` ERROR=0 | – |
| P2·09 | `MART_PHASE2`: `fct_sourcing_events`, `fct_bids`, `fct_requests`, `fct_approvals` with `contract: enforced: true` | marts pattern | `dbt build -s marts.phase2` ERROR=0 | – |
| P2·10 | KPIs 04, 05, 08, 10 + dbt unit tests on each KPI's logic (definitions confirmed with Diponkar first) | kpi_ models | `dbt test --select test_type:unit` passes; `sql/checks/kpi_04..10.sql` match | KPI definitions sign-off |
| P2·11 | Slim CI: `dbt build --select state:modified+ --defer --state prod-manifest/`, and the DAG import test on every PR | dbt.yml | a PR that touches one model builds only that model and its children | – |
| P2·12 | Tuning: load ~10M PO rows, find the slowest query in Query Profile, fix it, cluster `fct_spend` by date only if it helps; record the numbers | scale generator | `docs/performance_phase2.md` with before/after seconds and credits | warehouse use (small) |
| P2·13 | Power BI spec pages 5–6 (sourcing, contract process) in `docs/powerbi_spec.md` | spec format | every measure has a check query | – |
| P2·14 | Promote Phase 2 to test, then prod; one nightly run in prod | CI | the prod DAG run is green; AUDIT.DQ_RESULTS has Phase 2 tests | prod approval |

Proposed KPI meanings, to confirm in P2·10:
- 04: sourcing cycle time (event open → award).
- 05: competition, as average bids per event.
- 08: request-to-PO cycle time.
- 10: approval lead time.
