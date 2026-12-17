-- S2C bootstrap: run ONCE in Snowsight (Projects > Worksheets) as ACCOUNTADMIN.
-- Creates only what Terraform cannot create for itself. Everything else is Terraform.
use role accountadmin;

-- 1. Role Terraform runs as: creates databases/warehouses (SYSADMIN), roles/users (SECURITYADMIN, USERADMIN),
--    and the storage integration (CREATE INTEGRATION). No ACCOUNTADMIN for Terraform.
create role if not exists terraform_admin comment = 'S2C Terraform service role';
grant role sysadmin       to role terraform_admin;
grant role securityadmin  to role terraform_admin;
grant create integration on account to role terraform_admin;
grant role terraform_admin to role accountadmin;

-- 2. Service user with key-pair (public key from ~/.snowflake/svc_terraform.pub), no password.
create user if not exists svc_terraform
  type = service
  default_role = terraform_admin
  rsa_public_key = '<body of ~/.snowflake/svc_terraform.pub, without the BEGIN/END lines>'
  comment = 'S2C Terraform (key-pair, no password)';
grant role terraform_admin to user svc_terraform;

-- 3. Cost guard: resource monitors can only be created by ACCOUNTADMIN.
create resource monitor if not exists rm_s2c with
  credit_quota = 10
  frequency = monthly
  start_timestamp = immediately
  triggers on 75 percent do notify
           on 90 percent do suspend
           on 100 percent do suspend_immediate;
grant monitor, modify on resource monitor rm_s2c to role terraform_admin;
-- Account level, not per warehouse: only ACCOUNTADMIN can attach a monitor to a warehouse, and
-- Terraform does not run as ACCOUNTADMIN. Account level caps every warehouse in this account,
-- including WH_S2C_XS as soon as Terraform creates it. Fits a project account; on a shared
-- account use a warehouse-level monitor instead (ALTER WAREHOUSE ... SET RESOURCE_MONITOR, as ACCOUNTADMIN).
alter account set resource_monitor = rm_s2c;

-- 5. Phase 3 risk stream: tasks run as their owner role, and EXECUTE TASK is an account privilege
--    that only ACCOUNTADMIN may grant (Terraform's TERRAFORM_ADMIN got "Insufficient privileges").
grant execute task on account to role loader_dev;
grant execute task on account to role loader_test;
-- grant execute task on account to role loader_prod;   -- when Phase 3 is promoted to prod

-- 6. Phase 3 cost view: ACCOUNT_USAGE lives in the shared database SNOWFLAKE; reading it needs
--    IMPORTED PRIVILEGES, which only ACCOUNTADMIN may grant. Dev only until the view is promoted.
--    Then: dbt build --target dev --select cost_daily --vars '{enable_cost_views: true}'
grant imported privileges on database snowflake to role transformer_dev;

-- 4. Check: prints the account identifier (keep it out of GitHub; it goes in a GitHub secret).
select current_organization_name() || '-' || current_account_name() as account_identifier;
