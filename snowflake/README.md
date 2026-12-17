# Snowflake

Who creates what:

| Object | Created by | Why |
|---|---|---|
| `TERRAFORM_ADMIN` role, `SVC_TERRAFORM` user, resource monitor `RM_S2C` | `bootstrap.sql`, once, by a person as ACCOUNTADMIN | Terraform cannot create the identity it logs in with, and only ACCOUNTADMIN can create resource monitors |
| Warehouse, databases (`S2C_DEV`, `S2C_TEST`, `S2C`), `RAW`/`AUDIT` schemas, roles, service users, grants, storage integrations (one per environment) | Terraform, `infra/snowflake/` | account and security objects: reviewed in a plan, drift is visible |
| File formats, stage, RAW tables, `COPY INTO` | versioned SQL, `snowflake/sql/`, run by `scripts/snowflake_sql.py` as `LOADER_<ENV>` | data objects change with the data contracts; plain SQL is easier to read and test, and most of these are preview-only resources in the Terraform provider |
| Staging, core, marts, quarantine, `AUDIT.DQ_RESULTS` | dbt as `TRANSFORMER_<ENV>` | transformation layer |

Roles: `LOADER_<ENV>` (COPY INTO), `TRANSFORMER_<ENV>` (dbt), `REPORTER_<ENV>` (Power BI, read marts). All are granted to SYSADMIN. Service users use key-pair only (`TYPE = SERVICE`, no password): `SVC_DBT` has the TRANSFORMER roles, `SVC_AIRFLOW` the LOADER roles.

Cost: one X-Small warehouse, `AUTO_SUSPEND = 60`, capped by `RM_S2C`, set on the whole account by `bootstrap.sql` (only ACCOUNTADMIN can attach a monitor to a warehouse, and Terraform does not run as ACCOUNTADMIN) (10 credits a month: notify at 75 %, suspend at 90 %, suspend immediately at 100 %).
