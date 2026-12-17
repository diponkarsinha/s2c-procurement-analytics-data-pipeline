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
grant execute task on account to role loader_prod;

-- 6. Phase 3 cost view: ACCOUNT_USAGE lives in the shared database SNOWFLAKE; reading it needs
--    IMPORTED PRIVILEGES, which only ACCOUNTADMIN may grant. Dev only until the view is promoted.
--    Then: dbt build --target dev --select cost_daily --vars '{enable_cost_views: true}'
grant imported privileges on database snowflake to role transformer_dev;

-- 7. Phase 3 Iceberg history: external volumes are account objects that only ACCOUNTADMIN may create.
--    Dev only until promoted. Replace <tenant-id> with the Entra tenant ID (not stored in GitHub).
create external volume if not exists ev_s2c_dev
    storage_locations = ((
        name = 'lake-dev-iceberg'
        storage_provider = 'AZURE'
        storage_base_url = 'azure://sts2cdev.blob.core.windows.net/iceberg/'
        azure_tenant_id = '<tenant-id>'
    ))
    allow_writes = true;
grant usage on external volume ev_s2c_dev to role transformer_dev;
--    Then: (a) compare the app names: they should match, so the Snowflake app is already consented
desc external volume ev_s2c_dev;             -- STORAGE_LOCATION_1 -> AZURE_MULTI_TENANT_APP_NAME
desc storage integration si_s2c_lake_dev;    -- AZURE_MULTI_TENANT_APP_NAME
--    (b) set snowflake_iceberg_writer = true in infra/azure/envs/dev.tfvars (pull request, apply dev),
--    (c) wait a few minutes for the role, then this returns "success": true
select system$verify_external_volume('ev_s2c_dev');
--    (d) dbt build --target dev --select history --vars '{enable_iceberg: true}'

-- 8. Phase 3 finish: Iceberg history in test and prod, and Snowflake's subnets for the lake firewall.
--    (a) External volumes for test and prod (same Snowflake app as dev, already consented; the Azure
--        role comes from snowflake_iceberg_writer = true in envs/test.tfvars and envs/prod.tfvars).
create external volume if not exists ev_s2c_test
    storage_locations = ((
        name = 'lake-test-iceberg'
        storage_provider = 'AZURE'
        storage_base_url = 'azure://sts2ctest.blob.core.windows.net/iceberg/'
        azure_tenant_id = '<tenant-id>'
    ))
    allow_writes = true;
grant usage on external volume ev_s2c_test to role transformer_test;
create external volume if not exists ev_s2c_prod
    storage_locations = ((
        name = 'lake-prod-iceberg'
        storage_provider = 'AZURE'
        storage_base_url = 'azure://sts2cprod.blob.core.windows.net/iceberg/'
        azure_tenant_id = '<tenant-id>'
    ))
    allow_writes = true;
grant usage on external volume ev_s2c_prod to role transformer_prod;
select system$verify_external_volume('ev_s2c_test');   -- "success": true
select system$verify_external_volume('ev_s2c_prod');   -- "success": true
--    (b) Snowflake's Azure VNet subnet IDs (ACCOUNTADMIN only). Put the list, as JSON
--        (["/subscriptions/.../subnets/..."]), in the GitHub repository variable SNOWFLAKE_SUBNET_IDS.
--        They are Snowflake's subnets, not ours, but keep them out of code all the same.
select system$get_snowflake_platform_info();

-- 4. Check: prints the account identifier (keep it out of GitHub; it goes in a GitHub secret).
select current_organization_name() || '-' || current_account_name() as account_identifier;
