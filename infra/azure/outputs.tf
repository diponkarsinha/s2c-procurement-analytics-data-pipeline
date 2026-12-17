output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "lake_account_name" {
  value = azurerm_storage_account.lake.name
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.main.id
}

output "risk_queue_uri" {
  description = "Storage queue that Event Grid fills for Snowpipe (notification integration AZURE_STORAGE_QUEUE_PRIMARY_URI)."
  value       = "https://${azurerm_storage_account.lake.name}.queue.core.windows.net/${azurerm_storage_queue.snowpipe_risk.name}"
}

output "risk_eventhub" {
  description = "Event Hubs namespace host and hub name for the event generator (empty when run_eventhub is false)."
  value       = var.run_eventhub ? "${azurerm_eventhub_namespace.risk[0].name}.servicebus.windows.net/${azurerm_eventhub.risk_events[0].name}" : ""
}

output "api_app" {
  description = "Mock Ariba API Function App name and base URL (empty when run_api = false)."
  value = var.run_api ? {
    name = azurerm_function_app_flex_consumption.api[0].name
    url  = "https://${azurerm_function_app_flex_consumption.api[0].default_hostname}/api/requests"
  } : null
}
