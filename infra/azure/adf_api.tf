# Phase 2: pl_pull_ariba_api pages through the mock Ariba API (api.tf) until a page comes back
# empty and writes every page response, as-is, to raw/ariba_sourcing/requests/ (one JSON object per
# page, the same shape as the request files). The Snowflake COPY and stg_ariba__requests read it
# unchanged; staging keeps one row per request_id, so a re-pull on the same day is harmless.
#
# Key: the function key is read from Key Vault at run time (ADF managed identity, Key Vault Secrets
# User), never stored in Data Factory or in code.

resource "azurerm_data_factory_linked_service_key_vault" "main" {
  count           = var.run_api ? 1 : 0
  name            = "ls_key_vault"
  data_factory_id = azurerm_data_factory.main.id
  key_vault_id    = azurerm_key_vault.main.id
}

resource "azurerm_data_factory_linked_custom_service" "ariba_api" {
  count           = var.run_api ? 1 : 0
  name            = "ls_ariba_api"
  data_factory_id = azurerm_data_factory.main.id
  type            = "RestService"
  type_properties_json = jsonencode({
    url                               = "https://${azurerm_function_app_flex_consumption.api[0].default_hostname}/api/"
    enableServerCertificateValidation = true
    authenticationType                = "Anonymous"
    authHeaders = {
      "x-functions-key" = {
        type       = "AzureKeyVaultSecret"
        store      = { referenceName = azurerm_data_factory_linked_service_key_vault.main[0].name, type = "LinkedServiceReference" }
        secretName = azurerm_key_vault_secret.api_key[0].name
      }
    }
  })
}

resource "azurerm_data_factory_custom_dataset" "ariba_api_requests" {
  count                = var.run_api ? 1 : 0
  name                 = "ds_ariba_api_requests"
  data_factory_id      = azurerm_data_factory.main.id
  type                 = "RestResource"
  type_properties_json = jsonencode({ relativeUrl = "requests?page={page}" })

  linked_service {
    name = azurerm_data_factory_linked_custom_service.ariba_api[0].name
  }
}

locals {
  api_pull_activities = [
    {
      name = "copy_api_pages_to_raw"
      type = "Copy"
      policy = {
        timeout                = "0.00:30:00"
        retry                  = 2
        retryIntervalInSeconds = 60 # the first call may wake a cold Flex instance
      }
      inputs = [{ referenceName = "ds_ariba_api_requests", type = "DatasetReference" }]
      outputs = [{
        referenceName = local.ds_json
        type          = "DatasetReference"
        parameters = {
          container = "raw"
          folder    = "ariba_sourcing/requests"
          # One file per day: a re-run the same day overwrites it (idempotent).
          file = "@concat('ariba_api_requests_', formatDateTime(utcnow(), 'yyyyMMdd'), '.json')"
        }
      }]
      typeProperties = {
        source = {
          type               = "RestSource"
          httpRequestTimeout = "00:01:40"
          paginationRules = {
            "QueryParameters.{page}" = "RANGE:1::1"
            "EndCondition:$.result"  = "Empty"
          }
        }
        sink = {
          type           = "JsonSink"
          storeSettings  = { type = "AzureBlobFSWriteSettings" }
          formatSettings = { type = "JsonWriteSettings", filePattern = "setOfObjects" }
        }
        # No mapping: the response is written as-is (schema-agnostic copy).
      }
    }
  ]
}

resource "azurerm_data_factory_pipeline" "pull_ariba_api" {
  count           = var.run_api ? 1 : 0
  name            = "pl_pull_ariba_api"
  data_factory_id = azurerm_data_factory.main.id
  description     = "Page through the mock Ariba requests API until an empty page; write each page to raw/ariba_sourcing/requests/."
  activities_json = jsonencode(local.api_pull_activities)

  depends_on = [azurerm_data_factory_custom_dataset.ariba_api_requests]
}
