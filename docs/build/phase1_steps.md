# Phase 1: batch platform, dev → test → prod

Source: the Build book (S2C Platform Trainer), chapters CS to PB. For the exact commands, read the book step. This file adds, for each chapter, the check that proves it is done and the fixes to apply where the book disagrees with the project rules.

Rules for every step (they override the book):
- Do not run `gh pr merge` at the end of a block. Diponkar merges.
- Use plain branch names with no codes (`stage-and-formats`, not `sf-04-stage`).
- Write `Part of #N`, never `Closes #N`.
- Only CI changes test and prod, and only after approval. Never run `terraform apply` or `snow sql` against test or prod from the codespace.

## P1·02 Dev container (book CS·1–6), card #7
- **Check:** `terraform -version && tflint --version && az version -o tsv && gh --version && dbt --version && sqlfluff --version && ruff --version`. Every tool prints the version pinned in `.devcontainer/devcontainer.json` and `requirements-dev.txt`.
- **Fix:** the book's CS·3 expects gh 2.106.1 and dbt 1.13.0-b1. The pins in the repo are the source of truth. Skip book DB·1 (dbt is already pinned).
- **Gate:** Diponkar rebuilds the codespace.

## P1·03 Azure + Terraform (book TF·1–10), card #8
- **Check:** `terraform -chdir=infra/azure fmt -check && terraform -chdir=infra/azure validate`, plus `terraform plan -var-file=envs/dev.tfvars` shows `No changes`. Also `az group list --query "[?starts_with(name,'rg-s2c')].name" -o tsv` lists the tfstate, dev, test and prod groups.
- **Fix:** the region is `switzerlandnorth`. The alert email is a variable or secret, never `git config user.email` (that is the noreply address).
- **Gate:** login and the first apply of the state storage.

## P1·04 CI/CD + environments (book CI·1–8, IN·1 tooling), card #9
- **Check:** `gh api repos/{owner}/{repo}/environments -q '.environments[].name'` shows dev, test and prod. A test PR runs the `plan` check green. Pre-commit passes: `pre-commit run --all-files`.
- **Fix:**
  - Pin pre-commit hooks to the versions in `requirements-dev.txt` (sqlfluff 4.6.0, ruff 0.17.7).
  - Pin actions to a full release tag and write the versions in the README.
  - Give every deploy workflow `concurrency: deploy-${{ env }}`.
  - Change the PR template to use "Part of #".
- **Gate:** environment settings, reviewers, and federated credentials (Diponkar).

## P1·05 Azure foundation (book AZ·1–7), card #10
- **Check:** `az keyvault show -n kv-s2c-dev --query properties.enableRbacAuthorization` returns `true`. `az storage fs list --account-name sts2cdev --auth-mode login -o tsv --query "[].name"` lists landing, raw, quarantine and archive. The budget and the action group exist.
- **Fix:** none known.

## P1·06 Sources + ingestion (book IN·1–12), card #11
- **Check:**
  - A push to `data/incoming/` in the source repo runs the ingest workflow green.
  - `_SUCCESS` arrives last in `landing/`.
  - The `pl_ingest_files` run for dev is Succeeded.
  - A bad file lands in `quarantine/` with `reason.json`.
  - `docs/data_profile_phase1.md` and `docs/dq_rules_phase1.md` exist.
- **Fix:** first restore `data/incoming/sap/po_items` and `docs/` in the source repo if they were deleted by mistake (ask Diponkar).

## P1·07 Snowflake (book SF·1–12), card #12
- **Check (dev):**
  - `snow sql -q "show warehouses like 'WH_S2C_XS'"` shows auto_suspend 60.
  - The RAW tables exist in all three databases.
  - Running `02_copy_into_raw.sql` twice loads 0 rows the second time.
  - The resource monitor is attached.
- **Fix:**
  - Run SQL scripts as SYSADMIN or SECURITYADMIN where possible. ACCOUNTADMIN only for the integration and the monitor.
  - Test and prod RAW tables are created by CI or with Diponkar watching, not silently.
  - SF·12: create the PII tag and masking policy in all three databases. Tag the columns with a dbt `post-hook` (`alter view ... modify column ... set tag`), because staging models are views.
- **Gate:** key-pair setup, and the Azure consent for the storage integration.

## P1·08 dbt (book DB·2–7), card #13
- **Check:** `dbt build --target dev` ends with `ERROR=0`. `select count(*) from S2C_DEV.AUDIT.DQ_RESULTS` > 0. A second `dbt build -s marts+` adds no duplicate `line_key`.
- **Fix:**
  - Pin `dbt_utils` to one version and add `dbt_expectations` (pinned).
  - `log_dq_results`: add rule_id and reason columns and write with MERGE on (run_id, test_name).
  - Snapshot: use `check_cols` without `_loaded_at` / `_file_name` (or the timestamp strategy).
  - Build the missing dims: category, date, contract, cost centre, monthly FX. Build the staging models for cost centres and categories.
  - Add a `unique` test on `fct_spend.line_key` and severity per rule from `dq_rules_phase1.md`.
  - `dbt.yml`: PR → dev. Merge → test (environment `test`), then prod (environment `prod`, approval). Add `concurrency`.
- **Gate:** the GitHub secrets for Snowflake (Diponkar runs `gh secret set`).

## P1·09 Airflow (book AF·1–4, PB·5–8), card #14
- **Check:**
  - `docker compose exec scheduler airflow dags list-import-errors` prints nothing.
  - `airflow dags test s2c_daily <date>` is all green on dev.
  - A backfill of the same day leaves the row counts unchanged.
  - The pytest DagBag test passes in CI.
- **Fix:**
  - Build our own image with pinned providers. No `_PIP_ADDITIONAL_REQUIREMENTS`. Admin password from env, not admin/admin.
  - Give dbt its env vars (`SNOWFLAKE_ACCOUNT`, key path from Key Vault, `DBT_PROFILES_DIR`).
  - Add `on_failure_callback` (alert with task, run ID and error line) and a `store_dq_results` task.
  - Use one identity per environment. Use a managed identity on Azure Container Instances. In the codespace, use `az login` instead of a client secret (the AF·1 secret is not used).
- **Gate:** Azure Container Instances for prod (cost; it runs one week only).

## P1·10 Power BI spec + go live (book PB·2, PB·4, PB·9–10), card #15
- **Check:**
  - `docs/powerbi_spec.md` covers the connection, the model, every DAX measure and pages 1–4.
  - `sql/checks/kpi_*.sql` gives the same number as each KPI model.
  - 7 scheduled nights are logged in `docs/evidence/phase1/`.
  - `docs/performance_phase1.md` has before/after numbers.
- **Fix:**
  - No Power BI Desktop (Mac), so skip PB·1 and PB·3.
  - Scale generator: compute `NETWR = MENGE × NETPR`, not `'0'`.
  - Add `data/generated/` to `.gitignore`.
- **Gate:** the one-week run in prod, and switching the container off afterwards.
