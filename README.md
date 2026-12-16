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
| 1 | GitHub: repo, safety rules, board | in progress |
| 2 | Codespace (dev container) | planned |
| 3 | Azure + Terraform base | planned |
| 4–10 | CI/CD, Azure foundation, ingestion, Snowflake, dbt, Airflow, Power BI | planned |

## Build it yourself
Follow the build book in order, step by step: accounts → your computer → GitHub repo → board + workflow → codespace → Terraform → … Every command there has really been run.

## Repo layout
```
.devcontainer/     the dev container (Codespaces)
infra/bootstrap/   one-time scripts (Terraform state storage)
infra/azure/       Terraform for Azure, all phases
docs/              data profile, data quality rules, workflow, setup
profiling/         source data profiling SQL
scripts/           GitHub board scripts
```

## Cost and clean-up
Budget alert at 10 a month. Stop the codespace when idle. `terraform destroy` removes everything Terraform built; the state storage stays.

## Author
Diponkar Sinha · github.com/diponkarsinha
