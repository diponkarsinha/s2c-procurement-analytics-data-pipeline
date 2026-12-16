#!/usr/bin/env bash
# Phase 1 board: one card (epic) per Build-book step, its steps as checkboxes. Safe to run twice.
set -euo pipefail
REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
OWNER="${REPO%%/*}"
gh label create epic --color 5319e7 --description "One step of the build book" --force -R "$REPO"
gh label create phase-1 --color 0e8a16 --description "Phase 1" --force -R "$REPO"
gh api "repos/$REPO/milestones" -q '.[].title' | grep -qx "Phase 1" || gh api -X POST "repos/$REPO/milestones" -f title="Phase 1" >/dev/null
PROJ=$(gh project list --owner "$OWNER" --format json -q '.projects[] | select(.title=="S2C Data Platform") | .number' | head -n1)
[ -n "$PROJ" ] || PROJ=$(gh project create --owner "$OWNER" --title "S2C Data Platform" --format json -q .number)
gh project link "$PROJ" --owner "$OWNER" --repo "$REPO" >/dev/null 2>&1 || true
card() {
  local title="$1" body="$2" n url
  n=$(gh issue list -R "$REPO" --state all --label epic --json number,title -q ".[] | select(.title==\"$title\") | .number" | head -n1)
  if [ -n "$n" ]; then echo "exists #$n $title"; return; fi
  url=$(gh issue create -R "$REPO" --title "$title" --body "$body" --label epic,phase-1 --milestone "Phase 1")
  gh project item-add "$PROJ" --owner "$OWNER" --url "$url" >/dev/null
  echo "created $url"
}
card 'Phase 1 · Step 1 · GitHub' '**repo, codespace, safety rules, README, board, the cycle**

Build book steps (tick each one when it works):

- [ ] GH·1 Create a GitHub account and hide your email
- [ ] GH·2 Create the repo, and let it reach the source repo
- [ ] GH·3 Open a codespace with both repos
- [ ] GH·4 Check your commit name and email
- [ ] GH·5 Log gh in with your own account
- [ ] GH·6 Add .gitignore and .gitattributes
- [ ] GH·7 Check for secrets
- [ ] GH·8 Turn on secret scanning and push protection
- [ ] GH·9 Protect main with a ruleset
- [ ] GH·10 Prove it: a direct push must fail
- [ ] GH·11 Write the README and the issues log
- [ ] GH·12 Create the Phase 1 board
- [ ] GH·13 Make it a board with three columns
- [ ] GH·14 How to use the board
- [ ] GH·15 Every brick, 1: start a branch from main
- [ ] GH·16 Every brick, 2: commit and push
- [ ] GH·17 Every brick, 3: pull request and squash merge
- [ ] GH·18 Every brick, 4: clean up

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 2 · Your dev container (Docker)' '**your own container: Terraform, az, dbt, Docker**

Build book steps (tick each one when it works):

- [ ] CS·1 Write your own dev container file
- [ ] CS·2 Rebuild the codespace with it
- [ ] CS·3 Check every tool
- [ ] CS·4 Optional: open the codespace in VS Code on your Mac
- [ ] CS·5 The rule from now on
- [ ] CS·6 Stop it when you finish

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 3 · Azure + Terraform' '**budget, az login, state storage, first resource**

Build book steps (tick each one when it works):

- [ ] TF·1 Get an Azure subscription
- [ ] TF·2 Set a budget alert before building anything
- [ ] TF·3 Log in to Azure
- [ ] TF·4 Branch and folders
- [ ] TF·5 Create the state storage, once
- [ ] TF·6 Write the Terraform files
- [ ] TF·7 Initialise and validate
- [ ] TF·8 Plan, apply, plan again
- [ ] TF·9 Commit and merge
- [ ] TF·10 See it in Azure

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 4 · CI/CD + environments' '**dev → test → prod, approval before prod, OIDC login**

Build book steps (tick each one when it works):

- [ ] CI·1 Branch
- [ ] CI·2 Create the GitHub identity in Azure, once
- [ ] CI·3 Save the IDs and your email in GitHub
- [ ] CI·4 Three environments: dev, test, prod
- [ ] CI·5 Write the workflow
- [ ] CI·6 Pull request: watch the plan run
- [ ] CI·7 Make the plan a required check
- [ ] CI·8 Break it once

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 5 · Azure foundation' '**policy, budget, roles, Key Vault, alerts, Data Lake**

Build book steps (tick each one when it works):

- [ ] AZ·1 Move the hand-made rules out of the way
- [ ] AZ·2 Add the two new variables
- [ ] AZ·3 Tags, policy and budget (AZ-01)
- [ ] AZ·4 Roles: least privilege (AZ-02)
- [ ] AZ·5 Key Vault (AZ-03)
- [ ] AZ·6 Logs and alert email (AZ-04)
- [ ] AZ·7 Data Lake (AZ-05)

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 6 · Sources + ingestion' '**contracts, AzCopy, Azure SQL, ADF (promoted to test, prod)**

Build book steps (tick each one when it works):

- [ ] IN·1 Lint checks on every pull request (GH-01)
- [ ] IN·2 Data contracts (GH-02)
- [ ] IN·3 Identity for the source repo (GH-03)
- [ ] IN·4 Variables in the source repo
- [ ] IN·5 The ingest workflow with AzCopy (GH-03)
- [ ] IN·6 Azure SQL mock source (AZ-06)
- [ ] IN·7 Data Factory, its access, logs and failure alert (AZ-07)
- [ ] IN·8 Build pl_ingest_files in ADF Studio (AZ-07)
- [ ] IN·9 Watermark copy from Azure SQL (AZ-08)
- [ ] IN·10 Archive after a good load (AZ-09)
- [ ] IN·11 Promote the Data Factory pipelines to test and prod (CI)
- [ ] IN·12 Profile the lake with DuckDB (DK-01)

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 7 · Snowflake' '**one database per environment, RAW, COPY INTO**

Build book steps (tick each one when it works):

- [ ] SF·1 Create a Snowflake account
- [ ] SF·2 Keys for the Snowflake service users
- [ ] SF·3 Create the Terraform user in Snowflake, once
- [ ] SF·4 Start the Snowflake Terraform stack
- [ ] SF·5 Database, schemas and credit limit (SF-01)
- [ ] SF·6 Warehouse, roles and service users (SF-02)
- [ ] SF·7 Storage integration: Snowflake may read raw/ (SF-03)
- [ ] SF·8 Give Snowflake read access to raw/ (SF-03, Azure side)
- [ ] SF·9 Stage and file formats (SF-04)
- [ ] SF·10 RAW tables (SF-05)
- [ ] SF·11 COPY INTO (SF-06)
- [ ] SF·12 Personal data (SF-07)

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 8 · dbt' '**staging, core, tests, KPI mart, CI**

Build book steps (tick each one when it works):

- [ ] DB·1 Pin dbt to a stable version
- [ ] DB·2 dbt project, connection and sources (DBT-01)
- [ ] DB·3 Staging models (DBT-02)
- [ ] DB·4 Core: golden supplier and dimensions (DBT-03)
- [ ] DB·5 Tests and quarantine (DBT-04)
- [ ] DB·6 Mart and the four KPIs (DBT-05)
- [ ] DB·7 Dev, test and prod with CI (DBT-06)

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 9 · Airflow' '**in Docker, nightly run, re-runs**

Build book steps (tick each one when it works):

- [ ] AF·1 Airflow identity and its secret
- [ ] AF·2 Connections in Key Vault
- [ ] AF·3 Airflow in Docker and the DAG (AF-01)
- [ ] AF·4 Re-run a past day safely (AF-02)

Done when every box is ticked and every pull request (Part of #this) is merged.'
card 'Phase 1 · Step 10 · Power BI + go live' '**KPI pages, one real week, scale test**

Build book steps (tick each one when it works):

- [ ] PB·1 Get a Windows machine for Power BI Desktop
- [ ] PB·2 A Snowflake login for Power BI (PBI-01)
- [ ] PB·3 Pages 1–4 on the KPI mart (PBI-01)
- [ ] PB·4 KPI definitions and sign-off (PBI-02)
- [ ] PB·5 Package Airflow, the DAG and dbt as one image
- [ ] PB·6 A container registry and the Airflow identity (Terraform)
- [ ] PB·7 Build and push the image in GitHub Actions
- [ ] PB·8 Run the container in prod for the week
- [ ] PB·9 Run it for real for one week (AF-03)
- [ ] PB·10 Scale test with 10M rows (SF-08)

Done when every box is ticked and every pull request (Part of #this) is merged.'
echo "board: https://github.com/users/$OWNER/projects/$PROJ"
