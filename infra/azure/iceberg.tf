# Phase 3: history as Iceberg tables in the lake (dbt models/history, external volume EV_S2C_<ENV>).
# Snowflake writes Parquet data and Iceberg metadata to the iceberg/ container only: Contributor there,
# nothing elsewhere (it stays Reader on raw/). Same multi-tenant Snowflake app as the storage
# integration; switch on after bootstrap step 7 shows the same AZURE_MULTI_TENANT_APP_NAME
# (DESC EXTERNAL VOLUME vs DESC STORAGE INTEGRATION).
resource "azurerm_role_assignment" "snowflake_iceberg_writer" {
  count                = var.snowflake_iceberg_writer && var.snowflake_app_object_id != "" ? 1 : 0
  scope                = "${azurerm_storage_account.lake.id}/blobServices/default/containers/${azurerm_storage_container.zone["iceberg"].name}"
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.snowflake_app_object_id
  principal_type       = "ServicePrincipal"
}

# Snowflake asks for a user delegation key before it writes; Azure issues that key only at the
# storage-account scope, so the container role above alone fails with 403
# AuthorizationPermissionMismatch. Storage Blob Delegator grants just that one action and no data access.
resource "azurerm_role_assignment" "snowflake_iceberg_delegator" {
  count                = var.snowflake_iceberg_writer && var.snowflake_app_object_id != "" ? 1 : 0
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Delegator"
  principal_id         = var.snowflake_app_object_id
  principal_type       = "ServicePrincipal"
}
