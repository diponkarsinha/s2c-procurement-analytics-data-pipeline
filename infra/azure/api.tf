# Phase 2: mock Ariba requests API (GET /api/requests?page=n) on Azure Functions, Flex Consumption.
# The code lives in the source repo (api/ariba_requests) and its deploy_api workflow ships the zip.
#
# Cost: Flex Consumption bills per execution and GB-second, with a monthly free grant;
# with no always-ready instances an idle app costs nothing. The small storage account holds the
# deployment package (a few MB). Off by default (run_api = false); dev switches it on.
# No keys anywhere except the function key, which goes to Key Vault for Data Factory:
# the app reaches its storage with its managed identity, shared keys are off.

# tflint-ignore: azurerm_resources_missing_prevent_destroy # holds only the deployment zip, rebuilt by the source repo
resource "azurerm_storage_account" "api" {
  count                           = var.run_api ? 1 : 0
  name                            = "stapi${replace(local.suffix, "-", "")}"
  location                        = var.location
  resource_group_name             = azurerm_resource_group.main.name
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  tags                            = local.tags
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy # holds only the deployment zip, rebuilt by the source repo
resource "azurerm_storage_container" "api_package" {
  count                 = var.run_api ? 1 : 0
  name                  = "app-package"
  storage_account_id    = azurerm_storage_account.api[0].id
  container_access_type = "private"
}

resource "azurerm_service_plan" "api" {
  count               = var.run_api ? 1 : 0
  name                = "asp-api-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  os_type             = "Linux"
  sku_name            = "FC1" # Flex Consumption
  tags                = local.tags
}

resource "azurerm_function_app_flex_consumption" "api" {
  count               = var.run_api ? 1 : 0
  name                = "func-ariba-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  service_plan_id     = azurerm_service_plan.api[0].id

  storage_container_type      = "blobContainer"
  storage_container_endpoint  = "${azurerm_storage_account.api[0].primary_blob_endpoint}${azurerm_storage_container.api_package[0].name}"
  storage_authentication_type = "SystemAssignedIdentity"

  runtime_name           = "python"
  runtime_version        = "3.12"
  instance_memory_in_mb  = 512 # the smallest size: the API returns 100 rows of JSON
  maximum_instance_count = 40  # a ceiling, not a reservation (nothing is always-ready)

  # Host storage through the app's identity (shared keys are off). azurerm 4.81 writes AzureWebJobsStorage
  # as a key-based connection string on create and on every update of this resource, and offers no
  # identity option for it; with no key the host cannot start. So: this setting here, and after a
  # create or an update of the app, remove AzureWebJobsStorage once (docs/issues_log.md, P2 mock API):
  # az functionapp config appsettings delete -g <rg> -n <app> --setting-names AzureWebJobsStorage
  app_settings = {
    AzureWebJobsStorage__accountName = azurerm_storage_account.api[0].name
  }

  https_only                                     = true
  webdeploy_publish_basic_authentication_enabled = false # deploys use Entra ID, not publish passwords

  identity {
    type = "SystemAssigned"
  }

  site_config {
    minimum_tls_version = "1.2"
  }

  tags = local.tags
}

# The app's own identity reads and writes its deployment package and host state.
resource "azurerm_role_assignment" "api_storage" {
  count                = var.run_api ? 1 : 0
  scope                = azurerm_storage_account.api[0].id
  role_definition_name = "Storage Blob Data Owner"
  principal_id         = azurerm_function_app_flex_consumption.api[0].identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

# The source repo's delivery identity deploys the zip. Website Contributor on this one app only:
# it can deploy and restart the app, not touch any other resource.
resource "azurerm_role_assignment" "ingest_api_deploy" {
  count                = var.run_api && var.ingest_principal_id != "" ? 1 : 0
  scope                = azurerm_function_app_flex_consumption.api[0].id
  role_definition_name = "Website Contributor"
  principal_id         = var.ingest_principal_id
  principal_type       = "ServicePrincipal"
}

# Azure RBAC is eventually consistent: give the storage role time before reading host keys.
resource "time_sleep" "api_role_propagation" {
  count           = var.run_api ? 1 : 0
  create_duration = "120s"
  triggers        = { role = azurerm_role_assignment.api_storage[0].id }
}

data "azurerm_function_app_host_keys" "api" {
  count               = var.run_api ? 1 : 0
  name                = azurerm_function_app_flex_consumption.api[0].name
  resource_group_name = azurerm_resource_group.main.name

  depends_on = [time_sleep.api_role_propagation]
}

# Data Factory sends this in the x-functions-key header; it reads it from Key Vault, never from code.
# tflint-ignore: azurerm_resources_missing_prevent_destroy # the function key is re-read from the app on every apply; deleting it only breaks the API pull until the next apply
resource "azurerm_key_vault_secret" "api_key" {
  count        = var.run_api ? 1 : 0
  name         = "ariba-api-key"
  value        = data.azurerm_function_app_host_keys.api[0].default_function_key
  key_vault_id = azurerm_key_vault.main.id
  content_type = "x-functions-key for ${azurerm_function_app_flex_consumption.api[0].name}"

  depends_on = [azurerm_role_assignment.kv_secrets_deployer]
}

resource "azurerm_monitor_diagnostic_setting" "api" {
  count                      = var.run_api ? 1 : 0
  name                       = "to-log-analytics"
  target_resource_id         = azurerm_function_app_flex_consumption.api[0].id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "FunctionAppLogs"
  }
}
