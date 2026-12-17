output "storage_integration_app" {
  description = "Per environment: Snowflake's multi-tenant app in Azure. Consent it, then grant it Storage Blob Data Reader on that lake's raw/."
  value       = { for env, si in snowflake_storage_integration_azure.lake : env => si.describe_output[0].multi_tenant_app_name }
}

output "storage_integration_consent_url" {
  value = { for env, si in snowflake_storage_integration_azure.lake : env => si.describe_output[0].consent_url }
}
