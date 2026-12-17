# S2C procurement analytics data pipeline

A Source-to-Contract (procurement) data platform on **Azure, Snowflake, dbt, Airflow and Power BI**, built brick by brick with Terraform and pull requests.

## What it does
Daily SAP / Ariba-style export files (simulated) are uploaded to Azure, checked, loaded into Snowflake, cleaned and modelled with dbt, and shown as procurement KPIs in Power BI. Phase 1 covers KPI 01, 02, 03 and 11.

## Architecture
GitHub export folder → AzCopy → Data Lake landing/ → ADF checks → raw/ (bad files → quarantine/) → Snowflake RAW → dbt STAGING → CORE → MART → Power BI.
Airflow schedules the run. Terraform builds the Azure and Snowflake parts.

## Status
Phase 1 (KPI 01, 02, 03, 11):

| Step | What | Status |
|---|---|---|
| 1 | GitHub: repo, safety rules, board | done |
| 2 | Codespace (dev container) | done (versions pinned) |
| 3 | Azure + Terraform base | done (dev applied; test/prod via CI) |
| 4 | CI/CD: OIDC, environments, plan on PR, apply dev → test → prod | done |
| 5 | Azure foundation: Key Vault (RBAC), Log Analytics, alert email, Data Lake (landing, raw, quarantine, archive) | done |
| 6 | Sources + ingestion: contracts, AzCopy delivery, ADF checks → raw/ or quarantine/, SQL watermark copy | done |
| 7 | Snowflake: roles, key-pair users, storage integration, RAW tables, COPY INTO | in review, waits for the one-time bootstrap |
| 8 | dbt: staging, golden supplier, DQ with quarantine, KPIs 01/02/03/11 | in review |
| 9 | Airflow: `s2c_daily` DAG with retries and alerts | in review |
| 10 | Power BI spec + KPI check queries (`docs/powerbi_spec.md`, `sql/checks/`) | in progress |

## Build it yourself
Follow the Build book in order: accounts → GitHub repo and codespace → dev container → Terraform → CI/CD → Azure → ingestion → Snowflake → dbt → Airflow → Power BI. Steps already built are marked done in the status table.

## Tool versions (pinned)
| Tool | Version | Where pinned |
|---|---|---|
| Dev container image | `devcontainers/python:3.3.4-3.12-bookworm` (Python 3.12) | `.devcontainer/devcontainer.json` |
| Terraform / tflint | 1.17.3 / 0.66.0 | `.devcontainer/devcontainer.json` |
| Azure CLI | 2.94.1 | `.devcontainer/devcontainer.json` |
| GitHub CLI | 2.108.0 | `.devcontainer/devcontainer.json` |
| dbt-core / dbt-snowflake | 1.12.8 / 1.12.6 | `requirements-dev.txt` |
| sqlfluff (+ dbt templater) / ruff | 4.6.0 / 0.17.7 | `requirements-dev.txt` |
| pre-commit / duckdb / pytest | 4.7.0 / 2.0.1 / 9.2.0 | `requirements-dev.txt` |
| Terraform azurerm provider | 4.81.0 (`~> 4.0`) | `infra/azure/.terraform.lock.hcl` |
| tflint azurerm ruleset | 0.33.0 | `infra/azure/.tflint.hcl` |
| GitHub Actions | checkout v7.0.1, setup-terraform v4.0.1, setup-tflint v6.3.2, setup-python v7.1.0 | `.github/workflows/` |
| pre-commit hooks | pre-commit-hooks v6.0.0, pre-commit-terraform v1.110.0, ruff-pre-commit v0.17.7 | `.pre-commit-config.yaml` |

## Repo layout
Folders appear as the steps are built.
```
.devcontainer/       the dev container (Codespaces)                 Step 1–2
.github/workflows/   CI/CD: terraform, lint, adf, dbt, image        Step 4 on
infra/bootstrap/     one-time scripts (state storage, identities)   Step 3 on
infra/azure/         Terraform for Azure; envs/ = dev, test, prod   Step 3–5
infra/snowflake/     Terraform for Snowflake (databases, roles, …)  Step 7
snowflake/sql/       RAW tables, COPY INTO, personal data (SQL)     Step 7
sql/checks/          one check query per KPI, run by scripts/kpi_checks.py  Step 10
contracts/           data contracts, one per source table           Step 6
adf/  build/         Data Factory pipelines and their CI export     Step 6
profiling/           DuckDB profiling of the lake files             Step 6
s2c_dbt/             dbt project: staging, core, tests, KPI mart    Step 8
airflow/             Airflow DAG and settings; Dockerfile at root   Step 9–10
scripts/             GitHub board script                            Step 1
docs/                issues log, data profile, DQ rules, setup      Step 1 on
```

## Cost and clean-up
Budget: 10 EUR a month (alerts at 50 %, 80 % and 100 %). Stop the codespace when idle. `terraform destroy` removes everything Terraform built; the state storage stays.

## Author
Diponkar Sinha · github.com/diponkarsinha
