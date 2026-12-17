# Build progress

Read this at the start of every session; update it when a step changes status.
Status values: `todo`, `in-progress`, `waiting-merge #PR`, `done YYYY-MM-DD`, `broken: <error line>`, `needs-you: <what>`.

| Step | Card | Status | Proof (one line of real output) |
|---|---|---|---|
| P1·01 GitHub | #6 | done | PRs #1–#17 merged |
| P1·02 Dev container | #7 | needs-you: rebuild codespace, then run the check | PR #18 merged 2026-12-17; tools still missing before rebuild |
| P1·03 Azure + Terraform | #8 | done 2026-12-17 | dev apply: 4 added; re-plan: No changes |
| P1·04 CI/CD + environments | #9 | done | identity gh-s2c-terraform (4 OIDC subjects), envs dev/test/prod, pre-commit all passed |
| P1·05 Azure foundation | #10 | done | dev apply: 13 added (Key Vault, Log Analytics, action group, lake with 4 containers, lifecycle, diagnostics) |
| P1·06 Sources + ingestion | #11 | todo | |
| P1·07 Snowflake | #12 | todo | |
| P1·08 dbt | #13 | todo | |
| P1·09 Airflow | #14 | todo | |
| P1·10 Power BI spec + go live | #15 | todo | |
| P2·01–P2·14 | new cards | todo | see phase2_steps.md |
| P3·01–P3·14 | new cards | todo | see phase3_steps.md |
