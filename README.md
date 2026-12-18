# S2C procurement analytics data pipeline

A Source-to-Contract (procurement) data platform on **Azure, Snowflake, dbt, Airflow and Power BI**,
built step by step with Terraform and pull requests. Simulated SAP and Ariba systems (the companion
repo `s2c-source-contract-data-systems`) deliver files, a database, an API and a live event stream;
the platform checks, loads, models and reports them as 11 procurement KPIs.

## What it does
- **Batch (daily)**: SAP purchase orders, invoices, suppliers, FX rates and cost centers, Ariba contracts,
  categories, sourcing events, requests and approvals arrive in the Data Lake. Data Factory checks each
  delivery against its `_SUCCESS` manifest (good files → `raw/`, bad files → `quarantine/` with a reason),
  copies the mock SQL source incrementally (watermark), and pages through the mock Ariba API.
- **Snowflake + dbt**: `COPY INTO` RAW (load history skips files already loaded) → staging (typed, deduplicated)
  → core (golden supplier record by VAT, SCD2 supplier history, monthly FX) → marts per phase, with
  data-quality rules (warn keeps the row, error quarantines it) stored in `AUDIT.DQ_RESULTS`.
- **Streaming (Phase 3)**: supplier risk events (payload v1/v2/v3) → Event Hubs Capture → Event Grid →
  Snowpipe → stream + task → Snowpark procedure that merges into `CORE.RISK_CURRENT`.
- **Weekly**: ESG risk scores (JSON) and the savings tracker (Excel → typed Parquet).
- **Security**: bank details masked, row access by region, PII tag, key-pair service users, no secrets in code.
- **Reporting**: Power BI spec for 8 pages (`docs/powerbi_spec.md`) and a Snowflake check query per KPI
  (`sql/checks/`), so every number is provable without Power BI.

## Architecture
```mermaid
flowchart LR
  subgraph SRC["Source repo (simulated systems)"]
    F["SAP / Ariba files<br/>CSV, Parquet, XML, JSON, Excel"]
    DB[("Azure SQL<br/>goods receipts")]
    API["Mock Ariba API<br/>Azure Functions"]
    EV["Risk events<br/>v1 / v2 / v3"]
  end
  subgraph AZ["Azure (Terraform, per env)"]
    L["Data Lake<br/>landing → raw / quarantine → archive"]
    ADF["Data Factory<br/>checks, watermark copy, API pagination"]
    EH["Event Hubs + Capture"]
    EG["Event Grid → queue"]
    KV["Key Vault"]
    MON["Log Analytics + alerts<br/>email, app push"]
  end
  subgraph SF["Snowflake (Terraform + versioned SQL)"]
    RAW["RAW"] --> STG["STAGING"] --> CORE["CORE<br/>golden supplier, SCD2"] --> MART["MART_PHASE1..3<br/>facts + KPIs"]
    PIPE["Snowpipe → stream → task<br/>RISK_CURRENT"]
    ICE["HISTORY (Iceberg in the lake)"]
  end
  F -- AzCopy --> L
  DB --> ADF
  API --> ADF
  L --> ADF --> L
  EV --> EH --> L --> EG --> PIPE
  L -- COPY INTO --> RAW
  CORE --> ICE
  MART --> PBI["Power BI<br/>(spec + check queries)"]
  AF["Airflow s2c_daily"] -. orchestrates .-> ADF
  AF -. COPY INTO, dbt build, DQ .-> SF
  KV -. secrets .-> ADF
  AF -. failures .-> MON
```

The same code runs in **dev, test and prod**; only `S2C_ENV` / `envs/<env>.tfvars` change. Pull requests
plan every environment. A merge runs, per environment and in order dev → test → prod: a **plan job**
(its changes listed in the run summary, the plan file kept in the private state storage), then an **apply
job** that applies that exact plan. Prod's apply waits for a reviewer, who reads the prod plan first.

## Status
| Phase | What | Status |
|---|---|---|
| 1 | GitHub, dev container, Terraform base, CI/CD with OIDC, Azure foundation | done |
| 1 | Sources + ingestion (ADF checks, quarantine, SQL watermark copy, archive) | done |
| 1 | Snowflake (roles, key-pair users, storage integration, RAW, COPY INTO, resource monitor) | done |
| 1 | dbt (staging, golden supplier, DQ, KPIs 01, 02, 03, 11), Airflow `s2c_daily` with alerts | done |
| 1 | Power BI spec + KPI checks; 7 generated nights all green | done; prod live since 2026-12-17, 7 delivery days green, all 11 KPI checks pass |
| 2 | Ariba sourcing files, `MART_PHASE2`, KPIs 04, 05, 08, 10, slim CI, contracts on marts | done |
| 2 | Mock Ariba API (Azure Functions) + ADF REST pagination + Airflow task | done: 300 requests API → ADF → raw → staging in dev |
| 2 | Tuning on 10M rows (`docs/performance_phase2.md`) | done |
| 3 | ESG + savings weekly batch, `MART_PHASE3`, KPIs 06, 07, 09 | done |
| 3 | Masking, row access by region, PII tag | done, with the cost view (daily credits per warehouse) |
| 3 | Risk stream (Snowpipe, stream, task, Snowpark merge) | done: live in dev, test and prod; live-tested (100 events → 75 rows); task suspended between stream tests to save credits |
| 3 | Supplier history as Iceberg | done in dev, test and prod: Iceberg (Parquet + metadata) in each lake's `iceberg/` container (prod 216 rows) |
| 3 | Private endpoint and firewall for the lake | done in dev: private endpoint, firewall denies all but Azure services, Snowflake's subnets and allowed IPs (proven: outside refused, ADF and COPY INTO work); test/prod switch on with one line in `envs/{env}.tfvars` |
| 3 | Switch off everything paid | done: only the dev private endpoint (about 7 EUR a month) is billed while idle; delete when the project ends |

Step-by-step state with one line of proof per step: `docs/build/progress.md`.

## Known limits (said plainly)
- **Where Airflow runs.** The DAG runs in Docker Compose (in the codespace) with `S2C_ENV=dev|test|prod`.
  "Prod live" means prod data loaded and built by that same Airflow pointed at prod. There is no always-on
  scheduler: Azure Container Instances (the Dockerfile's `prod` stage) is designed but not deployed,
  because an always-on container would break the 10 EUR a month budget.
- **Re-running a day.** Files are safe to re-run (ADF overwrites `raw/`, COPY INTO keeps the newest load,
  dbt MERGEs by key). The SQL copy is a watermark copy, not a date-bounded one: re-running an old day does
  not re-copy that day's goods receipts; it copies whatever is newer than the stored watermark.
- **Lake firewall.** On in dev only; test and prod switch on with one line in `envs/{env}.tfvars`.
- **Power BI.** Specified, not built (no Power BI Desktop on macOS): every KPI is proven by a Snowflake
  check query instead (`sql/checks/`, `scripts/kpi_checks.py`).

## How to run it
Prerequisites: an Azure subscription, a Snowflake account, GitHub Codespaces (the dev container pins every tool).

1. **One-time bootstrap** (owner): `infra/bootstrap/create_tfstate.sh`, `create_github_oidc.sh`,
   `create_ingest_identity.sh`; `snowflake/bootstrap.sql` steps 1–8 as ACCOUNTADMIN.
2. **Infrastructure**: open a pull request; CI runs `fmt`, `validate`, `tflint` and `plan` for dev, test
   and prod. Merge → apply dev → test → prod (prod needs approval). Locally:
   ```bash
   cd infra/azure
   terraform init -backend-config=envs/backend.hcl -backend-config="key=azure-dev.tfstate"
   terraform plan -var-file=envs/dev.tfvars
   ```
3. **Snowflake account objects**: `infra/snowflake/` is planned on every pull request that touches it and,
   after a merge, applied by the `snowflake-terraform` workflow (plan first, then prod approval). Its key is the
   GitHub secret `SNOWFLAKE_TERRAFORM_PRIVATE_KEY`; the service users' public keys are the variable `SNOWFLAKE_PUBLIC_KEYS`.
4. **Snowflake load**: `python scripts/snowflake_sql.py --env dev` (stage, RAW tables, COPY INTO; logged in `AUDIT.LOAD_LOG`).
5. **dbt**: `cd dbt && dbt build --target dev` (models, tests, snapshots; DQ results stored).
6. **Prove the KPIs**: `python scripts/kpi_checks.py --env dev` → one OK/FAIL line per KPI.
7. **Airflow**: `cd airflow && docker compose up -d`, then `airflow dags test s2c_daily <date>`.
   Stop it after use: `docker compose down`.
8. **Deliveries**: in the source repo, run the `daily_delivery` workflow (a date, a number of days, a scale).

## Tool versions (pinned)
| Tool | Version | Where pinned |
|---|---|---|
| Dev container image | `devcontainers/python:3.3.4-3.12-bookworm` (Python 3.12) | `.devcontainer/devcontainer.json` |
| Terraform / tflint | 1.17.3 / 0.66.0 | `.devcontainer/devcontainer.json` |
| Azure CLI / GitHub CLI | 2.94.1 / 2.108.0 | `.devcontainer/devcontainer.json` |
| Terraform providers | azurerm 4.81.0 (`~> 4.0`), snowflake 2.25.0 (`~> 2.25`), azapi `~> 2.14`, time `~> 0.14` | `.terraform.lock.hcl` |
| tflint azurerm ruleset | 0.33.0 | `infra/azure/.tflint.hcl` |
| dbt-core / dbt-snowflake | 1.12.8 / 1.12.6 | `requirements-dev.txt`, `airflow/requirements-dbt.txt` |
| dbt packages | dbt_utils 1.4.2, dbt_expectations 0.10.10 | `dbt/packages.yml` |
| Airflow | 3.4.1 (`apache/airflow:slim-3.4.1-python3.12`), providers azure 15.5.0, snowflake 6.22.0 | `airflow/Dockerfile`, `airflow/requirements.txt` |
| sqlfluff (+ dbt templater) / ruff | 4.6.0 / 0.17.7 | `requirements-dev.txt` |
| pre-commit / duckdb / pytest | 4.7.0 / 2.0.1 / 9.2.0 | `requirements-dev.txt` |
| Mock API (source repo) | azure-functions 1.26.0, Python 3.12, Flex Consumption | `api/ariba_requests/requirements.txt` |
| GitHub Actions | checkout v7.0.1, setup-terraform v4.0.1, setup-tflint v6.3.2, setup-python v7.1.0, azure/login v3.1.0 | `.github/workflows/` |

## Repo layout
```
.devcontainer/       the dev container (Codespaces)
.github/workflows/   terraform (plan on PR), terraform-apply (plan, then apply dev → test → prod),
                     snowflake-terraform, dbt, dbt-build, checks
infra/bootstrap/     one-time scripts: state storage, GitHub OIDC identity, delivery identity
infra/azure/         Terraform for Azure; envs/ = dev, test, prod
infra/snowflake/     Terraform for Snowflake: databases, warehouse, roles, users, integrations
snowflake/           bootstrap.sql (ACCOUNTADMIN steps) and versioned SQL: stage, RAW, COPY INTO, risk stream
contracts/           data contracts, one per source table, checked in CI
dbt/                 staging, intermediate, core, marts per phase, governance, history (Iceberg), tests
sql/checks/          one check query per KPI, run by scripts/kpi_checks.py
airflow/             Dockerfile, docker-compose, DAG s2c_daily
scripts/             Snowflake SQL runner, KPI and security checks, DQ summary, Excel converter, profiling, tuning
tests/               pytest: DAG import, contracts, converter, security, Snowflake SQL
docs/                issues log, KPI definitions, DQ rules, data profile, security, Power BI spec, performance, evidence
```

## Costs
Smallest tiers everywhere: Snowflake X-Small with `AUTO_SUSPEND = 60`, Azure SQL serverless with
auto-pause (free offer), Data Factory and Functions billed per run, Event Hubs only during a stream test.

| Guard | Setting | Measured (2026-12-17) |
|---|---|---|
| Azure budget `s2c-monthly-budget` | 10 EUR a month, email alerts | 0.83 EUR spent this month (Azure cost data lags up to a day) |
| Snowflake resource monitor `RM_S2C` (account level) | 10 credits a month; notify 75 %, suspend 90 %, kill 100 % | 2.42 credits used |
| Event Hubs Standard, 1 TU, Capture | about 0.12 EUR an hour (0.027 TU + 0.091 Capture) | switched on only for a test, deleted after |
| Mock API (Flex Consumption) | per execution, free monthly grant | about 0 when idle |

Turn everything off: stop Airflow (`docker compose down`), keep `run_eventhub = false`, suspend the
warehouse (it auto-suspends after 60 s). Full clean-up, when wanted: delete the resource groups
`rg-s2c-dev`, `rg-s2c-test`, `rg-s2c-prod` (and `rg-s2c-tfstate` last) and drop the databases and
warehouse in Snowflake.

## What went wrong, and what it taught (issues log summary)
Every error is in `docs/issues_log.md` with the exact error line, the cause, the fix and the check added.
The main themes:

| Theme | Examples | Check added |
|---|---|---|
| Secrets and IDs in public logs | a plan file pushed to a pull request; the subscription ID inside an API URL and a base64 ID in CI logs | `.gitignore` + pre-commit hook for plan/state files; ids masked in every Terraform log line |
| Identity and permissions | OIDC subject format; Event Grid and Event Hubs Capture roles not yet effective; ACCOUNTADMIN-only grants | federated credentials recreated by a re-runnable script; `time_sleep` after role assignments; ACCOUNTADMIN steps collected in `bootstrap.sql` |
| Late and duplicate data | a re-run rewrote a raw file with a new ETag, so COPY loaded it twice; FX rates arriving after the spend | after each COPY only the newest load of each file is kept; `fct_spend` reprocesses lines when FX or contracts change, proven by the KPI checks |
| Local vs CI differences | tflint passing locally but failing in CI | run tflint with the same `--var-file` as CI |
| Azure region and capacity | Azure SQL provisioning restricted in Switzerland North for this subscription | query the service's region capabilities before adding it; the mock SQL source runs in Sweden Central |
| Performance | a 14-row MERGE taking 3.5 s | Query Profile first: compile time from a row access policy, fixed by reading the watermarks once |

## Author
Diponkar Sinha · github.com/diponkarsinha
