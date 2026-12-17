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
| P1·09 Airflow | #14 | waiting-merge #35 (after #33) | DagBag import test green in CI |
| P1·10 Power BI spec + go live | #15 | in-progress | `kpi_checks.py --env dev`: all KPI checks passed (KPI 01/02/03: 50 rows, KPI 11: 54 rows); go-live week and scale test left |
| P2·01–P2·14 | new cards | todo | see phase2_steps.md |
| P3·01–P3·14 | new cards | todo | see phase3_steps.md |
