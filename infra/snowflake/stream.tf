# Phase 3 risk stream, Snowflake side. Objects with data logic (pipe, stream, task, Snowpark
# procedure, RISK_CURRENT) are versioned SQL in snowflake/sql/04_risk_stream.sql; here only the
# account-level pieces: a schema, the notification integration and the privileges.

# Environments with the stream. Prod is added when Phase 3 is promoted (prod changes need approval).
locals {
  stream_envs = { for env, e in local.envs : env => e if contains(var.stream_envs, env) }
}

# STREAM schema: owned by LOADER's objects (pipe target, stream, task, procedure, RISK_CURRENT),
# read by TRANSFORMER (dbt joins RISK_CURRENT into supplier risk).
resource "snowflake_schema" "stream" {
  for_each = local.stream_envs
  database = snowflake_database.env[each.key].name
  name     = "STREAM"
  comment  = "Near-real-time risk events: Snowpipe target, stream, task and RISK_CURRENT."
}

resource "snowflake_grant_privileges_to_account_role" "loader_stream" {
  for_each          = local.stream_envs
  account_role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  privileges        = ["USAGE", "CREATE TABLE", "CREATE STREAM", "CREATE TASK", "CREATE PROCEDURE", "CREATE PIPE", "CREATE VIEW"]
  on_schema {
    schema_name = "\"${snowflake_database.env[each.key].name}\".\"${snowflake_schema.stream[each.key].name}\""
  }
}

# EXECUTE TASK (account privilege) is granted by ACCOUNTADMIN in snowflake/bootstrap.sql, step 5:
# TERRAFORM_ADMIN may not grant it.

resource "snowflake_grant_privileges_to_account_role" "transformer_stream_usage" {
  for_each          = local.stream_envs
  account_role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.key)}"].name
  privileges        = ["USAGE"]
  on_schema {
    schema_name = "\"${snowflake_database.env[each.key].name}\".\"${snowflake_schema.stream[each.key].name}\""
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer_read_stream" {
  for_each = { for p in setproduct(keys(local.stream_envs), ["TABLES", "VIEWS"]) : "${p[0]}-${p[1]}" => { env = p[0], kind = p[1] } }

  account_role_name = snowflake_account_role.fn["TRANSFORMER_${upper(each.value.env)}"].name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = each.value.kind
      in_schema          = "\"${snowflake_database.env[each.value.env].name}\".\"${snowflake_schema.stream[each.value.env].name}\""
    }
  }
}

# Snowpipe AUTO_INGEST on Azure: Event Grid puts BlobCreated messages on this environment's queue
# (infra/azure/stream.tf); Snowflake reads the queue through this integration.
resource "snowflake_notification_integration_inbound_azure_storage_queue" "risk" {
  for_each                        = local.stream_envs
  name                            = "NI_S2C_RISK_${upper(each.key)}"
  enabled                         = true
  azure_tenant_id                 = var.azure_tenant_id
  azure_storage_queue_primary_uri = "https://${each.value.lake}.queue.core.windows.net/snowpipe-risk-events"
  comment                         = "BlobCreated events for raw/stream/ of the ${each.key} lake (Snowpipe PIPE_RISK_EVENTS)."
}

resource "snowflake_grant_privileges_to_account_role" "loader_notification" {
  for_each          = local.stream_envs
  account_role_name = snowflake_account_role.fn["LOADER_${upper(each.key)}"].name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "INTEGRATION"
    object_name = snowflake_notification_integration_inbound_azure_storage_queue.risk[each.key].name
  }
}
