# Step 6: incremental copy from the mock source database (watermark pattern).
# The watermark is kept per environment in its own lake: raw/_control/watermarks/<table>.json.
# It moves only after the copy succeeded, so a failed run copies the same window again.

resource "azurerm_data_factory_linked_service_azure_sql_database" "source" {
  name                 = "ls_sql_source"
  data_factory_id      = azurerm_data_factory.main.id
  use_managed_identity = true
  connection_string    = "Data Source=${local.sql_source_fqdn};Initial Catalog=sqldb-s2c-source;Encrypt=True;Connection Timeout=60"
}

resource "azurerm_data_factory_custom_dataset" "sql_source" {
  name                 = "ds_sql_source"
  data_factory_id      = azurerm_data_factory.main.id
  type                 = "AzureSqlTable"
  type_properties_json = jsonencode({})

  linked_service {
    name = azurerm_data_factory_linked_service_azure_sql_database.source.name
  }
}

resource "azurerm_data_factory_custom_dataset" "lake_parquet" {
  name                 = "ds_lake_parquet"
  data_factory_id      = azurerm_data_factory.main.id
  type                 = "Parquet"
  parameters           = local.dataset_params
  type_properties_json = jsonencode({ location = local.lake_location, compressionCodec = "snappy" })

  linked_service {
    name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  }
}

locals {
  wm_folder = "_control/watermarks"
  sql_ds    = { referenceName = azurerm_data_factory_custom_dataset.sql_source.name, type = "DatasetReference" }

  sql_copy_activities = [
    {
      name = "check_watermark_file"
      type = "GetMetadata"
      typeProperties = {
        dataset   = { referenceName = local.ds_json, type = "DatasetReference", parameters = { container = "raw", folder = local.wm_folder, file = "@concat(pipeline().parameters.table, '.json')" } }
        fieldList = ["exists"]
        # ADF stores these as null; writing them avoids a diff on every plan.
        storeSettings  = null
        formatSettings = null
      }
    },
    {
      # First run: no file, the variable keeps its default (1900-01-01), so everything is copied.
      name      = "read_old_watermark"
      type      = "IfCondition"
      dependsOn = [{ activity = "check_watermark_file", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        expression = { value = "@activity('check_watermark_file').output.exists", type = "Expression" }
        ifTrueActivities = [
          {
            name = "lookup_old_watermark"
            type = "Lookup"
            typeProperties = {
              source       = { type = "JsonSource", storeSettings = { type = "AzureBlobFSReadSettings", recursive = false } }
              dataset      = { referenceName = local.ds_json, type = "DatasetReference", parameters = { container = "raw", folder = local.wm_folder, file = "@concat(pipeline().parameters.table, '.json')" } }
              firstRowOnly = true
            }
          },
          {
            name           = "set_old_watermark"
            type           = "SetVariable"
            dependsOn      = [{ activity = "lookup_old_watermark", dependencyConditions = ["Succeeded"] }]
            typeProperties = { variableName = "old_watermark", value = "@activity('lookup_old_watermark').output.firstRow.watermark" }
          }
        ]
      }
    },
    {
      name      = "lookup_new_watermark"
      type      = "Lookup"
      dependsOn = [{ activity = "read_old_watermark", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        source = {
          type           = "AzureSqlSource"
          sqlReaderQuery = { value = "@concat('select convert(varchar(27), max(', pipeline().parameters.watermark_column, '), 126) as watermark from dbo.', pipeline().parameters.table)", type = "Expression" }
        }
        dataset      = local.sql_ds
        firstRowOnly = true
      }
    },
    {
      name      = "new_rows"
      type      = "IfCondition"
      dependsOn = [{ activity = "lookup_new_watermark", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        # ISO-8601 strings sort like the timestamps they hold.
        expression = {
          value = "@and(not(empty(activity('lookup_new_watermark').output.firstRow?.watermark)), greater(activity('lookup_new_watermark').output.firstRow.watermark, variables('old_watermark')))"
          type  = "Expression"
        }
        ifTrueActivities = [
          {
            name = "copy_window"
            type = "Copy"
            typeProperties = {
              source = {
                type = "AzureSqlSource"
                sqlReaderQuery = {
                  value = "@concat('select *, ''', pipeline().RunId, ''' as _adf_run_id from dbo.', pipeline().parameters.table, ' where ', pipeline().parameters.watermark_column, ' > ''', variables('old_watermark'), ''' and ', pipeline().parameters.watermark_column, ' <= ''', activity('lookup_new_watermark').output.firstRow.watermark, '''')"
                  type  = "Expression"
                }
              }
              sink = { type = "ParquetSink", storeSettings = { type = "AzureBlobFSWriteSettings" } }
            }
            inputs = [local.sql_ds]
            outputs = [{
              referenceName = azurerm_data_factory_custom_dataset.lake_parquet.name
              type          = "DatasetReference"
              parameters = {
                container = "raw"
                folder    = "@concat('sql/', pipeline().parameters.table, '/', formatDateTime(utcNow(), 'yyyy/MM/dd'))"
                file      = "@concat(pipeline().parameters.table, '_', pipeline().RunId, '.parquet')"
              }
            }]
          },
          merge(local.write_reason, {
            name      = "save_new_watermark"
            dependsOn = [{ activity = "copy_window", dependencyConditions = ["Succeeded"] }]
            typeProperties = merge(local.write_reason.typeProperties, {
              url = "@concat('${azurerm_storage_account.lake.primary_blob_endpoint}raw/${local.wm_folder}/', pipeline().parameters.table, '.json')"
              body = {
                value = "@json(concat('{\"table\":\"', pipeline().parameters.table, '\",\"watermark\":\"', activity('lookup_new_watermark').output.firstRow.watermark, '\",\"previous\":\"', variables('old_watermark'), '\",\"rows\":', string(activity('copy_window').output.rowsCopied), ',\"run_id\":\"', pipeline().RunId, '\"}'))"
                type  = "Expression"
              }
            })
          })
        ]
      }
    }
  ]
}

resource "azurerm_data_factory_pipeline" "copy_sql_incremental" {
  name            = "pl_copy_sql_incremental"
  data_factory_id = azurerm_data_factory.main.id
  description     = "Copy rows changed since the last watermark from the mock source DB to raw/sql/<table>/ as Parquet, then move the watermark."
  parameters      = { table = "goods_receipts", watermark_column = "updated_at" }
  variables       = { old_watermark = "1900-01-01T00:00:00Z" } # ADF stores it with Z
  activities_json = jsonencode(local.sql_copy_activities)
}

output "sql_source_server" {
  value = local.sql_source_fqdn
}

output "adf_principal" {
  description = "Name of the factory's managed identity (a database user is created for it in the source DB)."
  value       = azurerm_data_factory.main.name
}
