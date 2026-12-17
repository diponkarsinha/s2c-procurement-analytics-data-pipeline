# Step 6: Data Factory that checks deliveries in landing/ and moves them to raw/ or quarantine/.

resource "azurerm_data_factory" "main" {
  name                   = "adf-${local.suffix}"
  location               = var.location
  resource_group_name    = azurerm_resource_group.main.name
  public_network_enabled = true
  tags                   = local.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_role_assignment" "adf_lake" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_data_factory.main.identity[0].principal_id
}

resource "azurerm_role_assignment" "adf_kv" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_data_factory.main.identity[0].principal_id
}

resource "azurerm_data_factory_linked_service_data_lake_storage_gen2" "lake" {
  name                 = "ls_lake"
  data_factory_id      = azurerm_data_factory.main.id
  url                  = azurerm_storage_account.lake.primary_dfs_endpoint
  use_managed_identity = true
}

locals {
  lake_location = {
    type       = "AzureBlobFSLocation"
    fileSystem = { value = "@dataset().container", type = "Expression" }
    folderPath = { value = "@dataset().folder", type = "Expression" }
    fileName   = { value = "@dataset().file", type = "Expression" }
  }
  dataset_params = {
    container = "String"
    folder    = "String"
    file      = "String"
  }
}

resource "azurerm_data_factory_custom_dataset" "lake_binary" {
  name                 = "ds_lake_binary"
  data_factory_id      = azurerm_data_factory.main.id
  type                 = "Binary"
  parameters           = local.dataset_params
  type_properties_json = jsonencode({ location = local.lake_location })

  linked_service {
    name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  }
}

resource "azurerm_data_factory_custom_dataset" "lake_json" {
  name                 = "ds_lake_json"
  data_factory_id      = azurerm_data_factory.main.id
  type                 = "Json"
  parameters           = local.dataset_params
  type_properties_json = jsonencode({ location = local.lake_location })

  linked_service {
    name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  }
}

locals {
  ds_bin  = azurerm_data_factory_custom_dataset.lake_binary.name
  ds_json = azurerm_data_factory_custom_dataset.lake_json.name

  item_folder = "@substring(item().path, 0, lastIndexOf(item().path, '/'))"
  item_file   = "@last(split(item().path, '/'))"

  binary_source = {
    type          = "BinarySource"
    storeSettings = { type = "AzureBlobFSReadSettings", recursive = false }
  }
  binary_sink = {
    type          = "BinarySink"
    storeSettings = { type = "AzureBlobFSWriteSettings" }
  }

  ingest_activities = [
    {
      name = "check_success_file"
      type = "GetMetadata"
      typeProperties = {
        dataset = {
          referenceName = local.ds_bin
          type          = "DatasetReference"
          parameters    = { container = "landing", folder = "@concat('_deliveries/', pipeline().parameters.date)", file = "_SUCCESS" }
        }
        fieldList = ["exists"]
      }
    },
    {
      name      = "stop_if_not_delivered"
      type      = "IfCondition"
      dependsOn = [{ activity = "check_success_file", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        expression = { value = "@activity('check_success_file').output.exists", type = "Expression" }
        ifFalseActivities = [{
          name           = "no_success_file"
          type           = "Fail"
          typeProperties = { message = "@concat('No _SUCCESS for delivery ', pipeline().parameters.date)", errorCode = "NO_SUCCESS" }
        }]
      }
    },
    {
      name      = "read_manifest"
      type      = "Lookup"
      dependsOn = [{ activity = "stop_if_not_delivered", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        source = {
          type          = "JsonSource"
          storeSettings = { type = "AzureBlobFSReadSettings", recursive = false }
        }
        dataset = {
          referenceName = local.ds_json
          type          = "DatasetReference"
          parameters    = { container = "landing", folder = "@concat('_deliveries/', pipeline().parameters.date)", file = "_SUCCESS" }
        }
        firstRowOnly = true
      }
    },
    {
      name      = "each_file"
      type      = "ForEach"
      dependsOn = [{ activity = "read_manifest", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        items        = { value = "@activity('read_manifest').output.firstRow.files", type = "Expression" }
        isSequential = false
        batchCount   = 4
        activities = [
          {
            name = "file_meta"
            type = "GetMetadata"
            typeProperties = {
              dataset = {
                referenceName = local.ds_bin
                type          = "DatasetReference"
                parameters    = { container = "landing", folder = local.item_folder, file = local.item_file }
              }
              fieldList = ["exists", "size"]
            }
          },
          {
            name      = "passes_checks"
            type      = "IfCondition"
            dependsOn = [{ activity = "file_meta", dependencyConditions = ["Succeeded"] }]
            typeProperties = {
              expression = {
                value = "@and(activity('file_meta').output.exists, equals(coalesce(activity('file_meta').output?.size, -1), item().bytes))"
                type  = "Expression"
              }
              ifTrueActivities = [{
                name           = "copy_to_raw"
                type           = "Copy"
                inputs         = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "landing", folder = local.item_folder, file = local.item_file } }]
                outputs        = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "raw", folder = local.item_folder, file = local.item_file } }]
                typeProperties = { source = local.binary_source, sink = local.binary_sink }
              }]
              ifFalseActivities = [
                {
                  name = "write_reason"
                  type = "WebActivity"
                  typeProperties = {
                    method = "PUT"
                    url    = "@concat('${azurerm_storage_account.lake.primary_blob_endpoint}quarantine/', item().path, '.reason.json')"
                    headers = {
                      "x-ms-blob-type" = "BlockBlob"
                      "x-ms-version"   = "2023-11-03"
                      "Content-Type"   = "application/json"
                    }
                    body = {
                      value = "@json(concat('{\"file\":\"', item().path, '\",\"delivery\":\"', pipeline().parameters.date, '\",\"rule\":\"', if(activity('file_meta').output.exists, 'SIZE_MISMATCH', 'MISSING_FILE'), '\",\"expected_bytes\":', string(item().bytes), ',\"run_id\":\"', pipeline().RunId, '\"}'))"
                      type  = "Expression"
                    }
                    authentication = { type = "MSI", resource = "https://storage.azure.com/" }
                  }
                },
                {
                  name           = "copy_to_quarantine"
                  type           = "Copy"
                  dependsOn      = [{ activity = "write_reason", dependencyConditions = ["Succeeded"] }]
                  inputs         = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "landing", folder = local.item_folder, file = local.item_file } }]
                  outputs        = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "quarantine", folder = local.item_folder, file = local.item_file } }]
                  typeProperties = { source = local.binary_source, sink = local.binary_sink }
                }
              ]
            }
          }
        ]
      }
    }
  ]

  archive_move = {
    type = "Copy"
    typeProperties = {
      source = {
        type = "BinarySource"
        storeSettings = {
          type                       = "AzureBlobFSReadSettings"
          recursive                  = true
          wildcardFileName           = "*"
          deleteFilesAfterCompletion = true
        }
      }
      sink = {
        type          = "BinarySink"
        storeSettings = { type = "AzureBlobFSWriteSettings", copyBehavior = "PreserveHierarchy" }
      }
    }
  }

  archive_activities = [
    merge(local.archive_move, {
      name    = "move_data_files"
      inputs  = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "landing", folder = "", file = "" } }]
      outputs = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "archive", folder = "", file = "" } }]
      typeProperties = merge(local.archive_move.typeProperties, {
        source = merge(local.archive_move.typeProperties.source, {
          storeSettings = merge(local.archive_move.typeProperties.source.storeSettings, {
            wildcardFolderPath = { value = "@concat('*/*/', pipeline().parameters.date)", type = "Expression" }
          })
        })
      })
    }),
    merge(local.archive_move, {
      name      = "move_success_file"
      dependsOn = [{ activity = "move_data_files", dependencyConditions = ["Succeeded"] }]
      inputs    = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "landing", folder = "", file = "" } }]
      outputs   = [{ referenceName = local.ds_bin, type = "DatasetReference", parameters = { container = "archive", folder = "", file = "" } }]
      typeProperties = merge(local.archive_move.typeProperties, {
        source = merge(local.archive_move.typeProperties.source, {
          storeSettings = merge(local.archive_move.typeProperties.source.storeSettings, {
            wildcardFolderPath = { value = "@concat('_deliveries/', pipeline().parameters.date)", type = "Expression" }
          })
        })
      })
    })
  ]
}

resource "azurerm_data_factory_pipeline" "ingest_files" {
  name            = "pl_ingest_files"
  data_factory_id = azurerm_data_factory.main.id
  description     = "Check one delivery (date YYYY/MM/DD) against its _SUCCESS manifest; good files to raw/, bad to quarantine/ with reason.json."
  parameters      = { date = "" }
  activities_json = jsonencode(local.ingest_activities)
}

resource "azurerm_data_factory_pipeline" "archive" {
  name            = "pl_archive"
  data_factory_id = azurerm_data_factory.main.id
  description     = "Move one delivery (date YYYY/MM/DD) from landing/ to archive/."
  parameters      = { date = "" }
  activities_json = jsonencode(local.archive_activities)
}

# ---------- Observability: run logs to Log Analytics, alert on any failed run ----------
resource "azurerm_monitor_diagnostic_setting" "adf" {
  name                           = "diag-adf"
  target_resource_id             = azurerm_data_factory.main.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "PipelineRuns"
  }
  enabled_log {
    category = "ActivityRuns"
  }
}

resource "azurerm_monitor_metric_alert" "adf_failed_runs" {
  name                = "alert-adf-failed-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_data_factory.main.id]
  description         = "A Data Factory pipeline run failed."
  severity            = 1
  frequency           = "PT5M"
  window_size         = "PT5M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.DataFactory/factories"
    metric_name      = "PipelineFailedRuns"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }
}
