# Airflow failure alerts: email + Azure mobile app push through the existing action group, no SMTP password.
# The DAG's on_failure_callback sends one row (dag, task, run id, error line) to Log Analytics via
# the Logs Ingestion API (Entra ID login). A log alert splits by those columns, so every failed task
# gives its own alert, and the email/push shows which task, which run and the error line.

resource "azurerm_log_analytics_workspace_table_custom_log" "airflow_failures" {
  name                    = "AirflowFailures_CL"
  workspace_id            = azurerm_log_analytics_workspace.main.id
  retention_in_days       = var.log_retention_days
  total_retention_in_days = var.log_retention_days
  description             = "One row per failed Airflow task try (s2c_daily)."

  # The table API spells it dateTime; the collection rule below uses datetime.
  column {
    name = "TimeGenerated"
    type = "dateTime"
  }
  dynamic "column" {
    for_each = local.airflow_failure_columns
    content {
      name = column.key
      type = column.value
    }
  }
}

locals {
  airflow_failure_columns = {
    Env       = "string"
    DagId     = "string"
    TaskId    = "string"
    RunId     = "string"
    TryNumber = "int"
    ErrorLine = "string"
    LogUrl    = "string"
  }
}

resource "azurerm_monitor_data_collection_endpoint" "airflow" {
  name                = "dce-airflow-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  description         = "Logs Ingestion endpoint for Airflow failure rows."
  tags                = local.tags
}

resource "azurerm_monitor_data_collection_rule" "airflow" {
  name                        = "dcr-airflow-${local.suffix}"
  location                    = var.location
  resource_group_name         = azurerm_resource_group.main.name
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.airflow.id
  tags                        = local.tags

  stream_declaration {
    stream_name = "Custom-AirflowFailures"
    column {
      name = "TimeGenerated"
      type = "datetime"
    }
    dynamic "column" {
      for_each = local.airflow_failure_columns
      content {
        name = column.key
        type = column.value
      }
    }
  }

  destinations {
    log_analytics {
      name                  = "law"
      workspace_resource_id = azurerm_log_analytics_workspace.main.id
    }
  }

  data_flow {
    streams       = ["Custom-AirflowFailures"]
    destinations  = ["law"]
    output_stream = "Custom-${azurerm_log_analytics_workspace_table_custom_log.airflow_failures.name}"
    transform_kql = "source"
  }
}

# Who may send rows: the identity Airflow runs as (codespace: the admin's az login; ACI: its managed identity).
resource "azurerm_role_assignment" "airflow_dcr_publisher" {
  for_each             = toset(compact([var.admin_object_id, var.airflow_principal_id]))
  scope                = azurerm_monitor_data_collection_rule.airflow.id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = each.value
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "airflow_task_failed" {
  name                 = "alert-airflow-failed-${local.suffix}"
  location             = var.location
  resource_group_name  = azurerm_resource_group.main.name
  scopes               = [azurerm_log_analytics_workspace.main.id]
  description          = "An Airflow task failed (s2c_daily). Dimensions: DAG, task, run id, error line."
  severity             = 1
  evaluation_frequency = "PT5M"
  window_duration      = "PT5M"
  enabled              = true
  tags                 = local.tags

  criteria {
    query                   = "AirflowFailures_CL | where Env == '${var.env}' | project TimeGenerated, DagId, TaskId, RunId, ErrorLine"
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    dynamic "dimension" {
      for_each = ["DagId", "TaskId", "RunId", "ErrorLine"]
      content {
        name     = dimension.value
        operator = "Include"
        values   = ["*"]
      }
    }

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.main.id]
    email_subject = "S2C ${var.env}: Airflow task failed"
  }

  depends_on = [azurerm_monitor_data_collection_rule.airflow]
}

output "airflow_logs_ingestion" {
  description = "Endpoint and rule the Airflow callback sends failure rows to (not secret)."
  value = {
    endpoint = azurerm_monitor_data_collection_endpoint.airflow.logs_ingestion_endpoint
    rule_id  = azurerm_monitor_data_collection_rule.airflow.immutable_id
    stream   = "Custom-AirflowFailures"
  }
}
