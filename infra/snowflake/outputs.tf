output "storage_integration_app" {
  description = "Per environment: Snowflake's multi-tenant app in Azure. Consent it, then grant it Storage Blob Data Reader on that lake's raw/."
  value       = { for env, si in snowflake_storage_integration_azure.lake : env => si.describe_output[0].multi_tenant_app_name }
}

output "storage_integration_consent_url" {
  value = { for env, si in snowflake_storage_integration_azure.lake : env => si.describe_output[0].consent_url }
}

output "risk_notification_app" {
  description = "Snowflake's Entra app for the queue integration (must hold Storage Queue Data Contributor on the queue)."
  value       = { for env, ni in snowflake_notification_integration_inbound_azure_storage_queue.risk : env => try(ni.describe_output[0].azure_multi_tenant_app_name, null) }
}

output "risk_notification_consent_url" {
  value = { for env, ni in snowflake_notification_integration_inbound_azure_storage_queue.risk : env => try(ni.describe_output[0].azure_consent_url, null) }
}
