# Data protection (Phase 3)

| Control | Where | How | Proof |
|---|---|---|---|
| Least privilege | Terraform `infra/snowflake` | access per role: LOADER loads RAW, TRANSFORMER builds, REPORTER reads marts only (never CORE or STAGING); service users key-pair only, secondary roles off | `scripts/security_checks.py` logs in as the reporter roles |
| Masking of bank details | dbt `macros/governance.sql`, policy `GOVERNANCE.MASK_PII_STRING` | every column with `meta: {pii: true}` (today `CORE.DIM_SUPPLIER.IBAN`) gets the policy; only `TRANSFORMER_<ENV>` sees the value, everyone else `****` + last 4. The policy follows the column into views, so `MART_PHASE1.DIM_SUPPLIER` shows `****6209` to REPORTER | `OK masking: REPORTER_DEV sees ['****6209']` |
| PII tag | `GOVERNANCE.PII` | set on the same columns, so `TAG_REFERENCES` lists every PII column | `PII  DIM_SUPPLIER  IBAN` |
| Row access by region | policy `GOVERNANCE.RAP_COMPANY_REGION` on every mart table with `COMPANY_CODE` | role → region in `GOVERNANCE.REGION_ACCESS`, company → region in `GOVERNANCE.COMPANY_CODES` (both from vars in `dbt_project.yml`). `REPORTER_<ENV>` sees all; `REPORTER_EMEA_<ENV>` only EMEA, and so on; a role not listed sees **no rows** | EMEA sees 1000, 2000; AMER 3000, 4000; APAC 5000; the three add up to the full 578.4 M EUR |
| Cost view | `GOVERNANCE.COST_DAILY` (dbt, off until bootstrap step 6) | credits per day and warehouse from `ACCOUNT_USAGE`, estimated cost, query count, slowest query | needs the grant first |

## Why the policies are owned by dbt's role

Snowflake has two ways to attach a policy:
- **Centralised:** a role with the account privilege `APPLY MASKING POLICY` / `APPLY ROW ACCESS POLICY`. Only ACCOUNTADMIN can grant that.
- **Decentralised:** the role that owns both the policy and the table can attach it.

dbt rebuilds the tables, and a `create or replace` drops the policies. So the role that builds the table must put them back in the same run anyway. This project uses the decentralised way: TRANSFORMER creates schema `GOVERNANCE`, owns the policies and re-attaches them in a post-hook.

Trade-off: the team that builds the data also controls who sees it. In a bigger company, a security team would own the policies and the tag, and use **tag-based masking** (`ALTER TAG pii SET MASKING POLICY ...`): every column tagged PII is masked automatically, with no post-hook. That needs `APPLY MASKING POLICY` on the account, so it is the right move once a security role exists.

## Two layers for regions

Snowflake row access protects every tool that connects with a regional role. Power BI connects with one role (REPORTER), so Power BI adds its own row-level security by `USERPRINCIPALNAME()` (see `docs/powerbi_spec.md`, section 14). Both layers read the same company → region list (`MART_PHASE1.DIM_COMPANY`).

## Lake network (Phase 3)
Two switches per environment in `infra/azure/envs/{env}.tfvars` (`infra/azure/network.tf`):

| Switch | What it does | Cost | Where on |
|---|---|---|---|
| `lake_private_endpoint` | private endpoint (`blob`) in `vnet-s2c-{env}`, private DNS zone `privatelink.blob.core.windows.net` | about 7 EUR a month per endpoint | dev |
| `lake_firewall` | default **Deny**; allowed: trusted Azure services with their identities (ADF, Event Grid, Event Hubs Capture), this environment's Data Factory as a resource instance rule, Snowflake's VNet subnets; people open it for their own IP with `scripts/lake_firewall.sh` | free | after `SNOWFLAKE_SUBNET_IDS` is set |

- **Snowflake** is in the same Azure region as the lake, and Azure ignores IP rules for same-region
  traffic, so Snowflake is allowed by its subnet IDs (`SYSTEM$GET_SNOWFLAKE_PLATFORM_INFO()`, bootstrap step 8).
- **Writers outside Azure** open a rule for their own IP and close it after:
  `scripts/lake_firewall.sh open dev` … `scripts/lake_firewall.sh close dev` (Airflow in the codespace,
  the source repo's delivery runner when its variable `LAKE_FIREWALL` is `on`).
- **Terraform** manages the lake through Azure Resource Manager only (`data_plane_available = false`),
  so the firewall never blocks a plan or an apply.
- **Check**: from an IP that is not allowed, `az storage blob list --account-name sts2c<env> -c raw --auth-mode login`
  fails with `AuthorizationFailure`; ADF ingest and `COPY INTO` still succeed.
