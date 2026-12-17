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
