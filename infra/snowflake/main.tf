# Snowflake account objects for S2C. Data objects (file formats, stages, RAW tables, COPY INTO)
# are versioned SQL in snowflake/sql/, applied by scripts/snowflake_sql.py.

locals {
  envs = var.envs
  # Functional roles per environment. Access is granted to these roles, roles to users.
  roles = merge([for env, e in local.envs : {
    "LOADER_${upper(env)}"      = { env = env, comment = "Loads files into ${e.database}.RAW (COPY INTO)" }
    "TRANSFORMER_${upper(env)}" = { env = env, comment = "Runs dbt in ${e.database}" }
    "REPORTER_${upper(env)}"    = { env = env, comment = "Reads marts in ${e.database} (Power BI)" }
  }]...)
}

# ---------- Compute: one X-Small warehouse, suspended after 60 s, capped by the resource monitor ----------
resource "snowflake_warehouse" "xs" {
  name                = "WH_S2C_XS"
  warehouse_size      = var.warehouse_size
  auto_suspend        = 60
  auto_resume         = true
  initially_suspended = true
  min_cluster_count   = 1
  max_cluster_count   = 1
  comment             = "S2C loads, dbt and reports. Smallest size first; measure before scaling."
  # No resource_monitor here: only ACCOUNTADMIN may attach a warehouse to a monitor, and Terraform
  # runs as TERRAFORM_ADMIN. RM_S2C is set on the whole account by bootstrap.sql, so it caps this
  # warehouse (and any later one) from the first second.
}

# ---------- Storage: one database per environment ----------
resource "snowflake_database" "env" {
  for_each                    = local.envs
  name                        = each.value.database
  data_retention_time_in_days = each.key == "prod" ? 7 : 1
  comment                     = "S2C ${each.key}"
}

resource "snowflake_schema" "raw" {
  for_each = local.envs
  database = snowflake_database.env[each.key].name
  name     = "RAW"
  comment  = "Files as delivered: text and VARIANT, plus file name and load time."
}

resource "snowflake_schema" "audit" {
  for_each = local.envs
  database = snowflake_database.env[each.key].name
  name     = "AUDIT"
  comment  = "Data quality results and load logs."
}

# ---------- Roles ----------
resource "snowflake_account_role" "fn" {
  for_each = local.roles
  name     = each.key
  comment  = each.value.comment
}

# SYSADMIN sees every functional role (standard role hierarchy).
resource "snowflake_grant_account_role" "to_sysadmin" {
  for_each         = local.roles
  role_name        = snowflake_account_role.fn[each.key].name
  parent_role_name = "SYSADMIN"
}

resource "snowflake_grant_privileges_to_account_role" "warehouse" {
  for_each          = local.roles
  account_role_name = snowflake_account_role.fn[each.key].name
  privileges        = ["USAGE", "OPERATE"]
  on_account_object {
    object_type = "WAREHOUSE"
    object_name = snowflake_warehouse.xs.name
  }
}

resource "snowflake_grant_privileges_to_account_role" "db_usage" {
  for_each          = local.roles
  account_role_name = snowflake_account_role.fn[each.key].name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.env[each.value.env].name
  }
}

# LOADER: owns what it creates in RAW (tables, stages, file formats).
resource "snowflake_grant_privileges_to_account_role" "loader_raw" {
  for_each          = local.envs
  account_role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  privileges        = ["USAGE", "CREATE TABLE", "CREATE STAGE", "CREATE FILE FORMAT", "CREATE VIEW"]
  on_schema {
    schema_name = "\"${snowflake_database.env[each.key].name}\".\"${snowflake_schema.raw[each.key].name}\""
  }
}

resource "snowflake_grant_privileges_to_account_role" "loader_audit" {
  for_each          = local.envs
  account_role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  privileges        = ["USAGE", "CREATE TABLE"]
  on_schema {
    schema_name = "\"${snowflake_database.env[each.key].name}\".\"${snowflake_schema.audit[each.key].name}\""
  }
}

# TRANSFORMER: reads RAW, creates its own schemas (staging, core, marts, quarantine) and writes AUDIT.
resource "snowflake_grant_privileges_to_account_role" "transformer_db" {
  for_each          = local.envs
  account_role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.key)}"].name
  privileges        = ["CREATE SCHEMA"]
  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.env[each.key].name
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer_schemas" {
  for_each = { for p in setproduct(keys(local.envs), ["RAW", "AUDIT"]) : "${p[0]}-${p[1]}" => { env = p[0], schema = p[1] } }

  account_role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.value.env)}"].name
  privileges        = each.value.schema == "AUDIT" ? ["USAGE", "CREATE TABLE"] : ["USAGE"]
  on_schema {
    schema_name = "\"${snowflake_database.env[each.value.env].name}\".\"${each.value.schema}\""
  }
  depends_on = [snowflake_schema.raw, snowflake_schema.audit]
}

resource "snowflake_grant_privileges_to_account_role" "transformer_read_raw" {
  for_each = { for p in setproduct(keys(local.envs), ["TABLES", "VIEWS"]) : "${p[0]}-${p[1]}" => { env = p[0], kind = p[1] } }

  account_role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.value.env)}"].name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = each.value.kind
      in_schema          = "\"${snowflake_database.env[each.value.env].name}\".\"${snowflake_schema.raw[each.value.env].name}\""
    }
  }
}

# REPORTER: read access to marts is granted by dbt (grants config) on the models it builds.

# ---------- Service users: key-pair only ----------
resource "snowflake_service_user" "dbt" {
  name              = "SVC_DBT"
  rsa_public_key    = var.public_keys["dbt"]
  default_role      = "TRANSFORMER_DEV"
  default_warehouse = snowflake_warehouse.xs.name
  comment           = "dbt (local, CI, Airflow). Key-pair, no password."
  # Only the role named in the session is active. With the default (secondary roles ALL) every
  # granted role is active at once, so a dev session could also write to test and prod.
  default_secondary_roles_option = "NONE"
}

resource "snowflake_service_user" "airflow" {
  name              = "SVC_AIRFLOW"
  rsa_public_key    = var.public_keys["airflow"]
  default_role      = "LOADER_DEV"
  default_warehouse = snowflake_warehouse.xs.name
  comment           = "Airflow COPY INTO and DQ logging. Key-pair, no password."
  # Only the role named in the session is active. With the default (secondary roles ALL) every
  # granted role is active at once, so a dev session could also write to test and prod.
  default_secondary_roles_option = "NONE"
}

# One key per tool; the environment is chosen by role. Trade-off: fewer keys to manage,
# but a leaked dbt key reaches every environment. Separate users per environment win once
# different people or systems run prod.
resource "snowflake_grant_account_role" "dbt_roles" {
  for_each  = local.envs
  role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.key)}"].name
  user_name = snowflake_service_user.dbt.name
}

resource "snowflake_grant_account_role" "airflow_roles" {
  for_each  = local.envs
  role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  user_name = snowflake_service_user.airflow.name
}

# ---------- Lake access without keys: one storage integration per environment ----------
# One per environment, so LOADER_DEV cannot point a stage at the prod lake: Snowflake checks
# storage_allowed_locations before Azure RBAC is ever asked. Azure side: consent + Storage Blob
# Data Reader on raw/ of that environment's lake only.
resource "snowflake_storage_integration_azure" "lake" {
  for_each                  = local.envs
  name                      = "SI_S2C_LAKE_${upper(each.key)}"
  enabled                   = true
  azure_tenant_id           = var.azure_tenant_id
  storage_allowed_locations = ["azure://${each.value.lake}.blob.core.windows.net/raw/"]
  comment                   = "Read raw/ of the ${each.key} lake."
}

resource "snowflake_grant_privileges_to_account_role" "loader_integration" {
  for_each          = local.envs
  account_role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "INTEGRATION"
    object_name = snowflake_storage_integration_azure.lake[each.key].name
  }
}
