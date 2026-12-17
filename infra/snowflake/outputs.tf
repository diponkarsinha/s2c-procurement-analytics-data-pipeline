output "storage_integration_app" {
  description = "Snowflake's multi-tenant app in Azure: consent it, then grant it Storage Blob Data Reader on raw/."
  value       = snowflake_storage_integration_azure.lake.describe_output[0].multi_tenant_app_name
}

output "storage_integration_consent_url" {
  value = snowflake_storage_integration_azure.lake.describe_output[0].consent_url
}
