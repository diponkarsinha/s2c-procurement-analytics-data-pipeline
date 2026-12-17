# Phase 3 risk event stream:
#   generator → Event Hubs (Standard, 1 TU) → Capture (Avro) to raw/stream/ → Event Grid BlobCreated
#   → storage queue → Snowflake notification integration → Snowpipe PIPE_RISK_EVENTS (AUTO_INGEST).
#
# Cost: the Event Hubs namespace (with Capture) is the only part billed by the hour, so it sits behind
# run_eventhub (false by default) and is removed again after each test. The queue and the Event Grid
# subscription cost only per message and stay, so Snowpipe's notification integration keeps working.
# No keys anywhere: Capture, Event Grid delivery and Snowflake all use identities + RBAC.

# tflint-ignore: azurerm_resources_missing_prevent_destroy # created for a test and deleted after it (cost); holds no data: Capture writes to the lake
resource "azurerm_eventhub_namespace" "risk" {
  count                        = var.run_eventhub ? 1 : 0
  name                         = "evhns-${local.suffix}"
  location                     = azurerm_resource_group.main.location
  resource_group_name          = azurerm_resource_group.main.name
  sku                          = "Standard" # Capture needs Standard; Basic has no Capture
  capacity                     = 1          # 1 throughput unit
  local_authentication_enabled = false      # Entra ID only, no SAS keys
  tags                         = local.tags

  identity {
    type = "SystemAssigned" # Capture writes to the lake with this identity
  }
}

resource "azurerm_role_assignment" "capture_to_raw" {
  count                = var.run_eventhub ? 1 : 0
  scope                = "${azurerm_storage_account.lake.id}/blobServices/default/containers/${azurerm_storage_container.zone["raw"].name}"
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_eventhub_namespace.risk[0].identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

# A new role assignment takes a few minutes to work. Creating the hub at once failed with
# "Error returned from 'BlobContainer' when making a test call ... not authorized" (Capture checks
# its access while the hub is created). Waits only when the role is new, not on every apply.
resource "time_sleep" "capture_role_propagation" {
  count           = var.run_eventhub ? 1 : 0
  create_duration = "180s"
  triggers        = { role = azurerm_role_assignment.capture_to_raw[0].id }
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy # created for a test and deleted after it (cost); holds no data: Capture writes to the lake
resource "azurerm_eventhub" "risk_events" {
  count             = var.run_eventhub ? 1 : 0
  name              = "risk-events"
  namespace_id      = azurerm_eventhub_namespace.risk[0].id
  partition_count   = 2
  message_retention = 1

  capture_description {
    enabled             = true
    encoding            = "Avro"
    interval_in_seconds = 60       # a file a minute at most, so a test shows rows within minutes
    size_limit_in_bytes = 10485760 # or every 10 MB
    skip_empty_archives = true     # no empty files when nothing is sent

    destination {
      name                        = "EventHubArchive.AzureBlockBlob"
      blob_container_name         = azurerm_storage_container.zone["raw"].name
      archive_name_format         = "stream/{Namespace}/{EventHub}/{PartitionId}/{Year}/{Month}/{Day}/{Hour}/{Minute}/{Second}"
      storage_account_id          = azurerm_storage_account.lake.id
      storage_authentication_type = "SystemAssigned"
    }
  }

  depends_on = [time_sleep.capture_role_propagation]
}

# Who may send events: the owner (tests from the codespace) and the source repo's delivery identity.
resource "azurerm_role_assignment" "risk_sender" {
  for_each             = var.run_eventhub ? toset(compact([var.admin_object_id, var.ingest_principal_id])) : toset([])
  scope                = azurerm_eventhub.risk_events[0].id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = each.value
}

# ---------- Always on (pay per message): queue + Event Grid → Snowpipe ----------

resource "azurerm_storage_queue" "snowpipe_risk" {
  name               = "snowpipe-risk-events"
  storage_account_id = azurerm_storage_account.lake.id

  # Snowpipe's notification integration points at this queue: losing it silently stops the pipe.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_eventgrid_system_topic" "lake" {
  name                = "egst-${local.suffix}-lake"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  source_resource_id  = azurerm_storage_account.lake.id
  topic_type          = "Microsoft.Storage.StorageAccounts"
  tags                = local.tags

  identity {
    type = "SystemAssigned" # delivers to the queue without a key
  }
}

# Account scope, not queue scope: with the role on the queue only, Event Grid's delivery check failed
# ("Managed Identity Authorization Error", twice, minutes apart). The role only sends messages to queues.
resource "azurerm_role_assignment" "eventgrid_to_queue" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Queue Data Message Sender"
  principal_id         = azurerm_eventgrid_system_topic.lake.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_eventgrid_system_topic_event_subscription" "risk_capture" {
  name                 = "risk-capture-to-snowpipe"
  system_topic         = azurerm_eventgrid_system_topic.lake.name
  resource_group_name  = azurerm_resource_group.main.name
  included_event_types = ["Microsoft.Storage.BlobCreated"]

  subject_filter {
    subject_begins_with = "/blobServices/default/containers/raw/blobs/stream/"
    subject_ends_with   = ".avro"
  }

  delivery_identity {
    type = "SystemAssigned"
  }

  storage_queue_endpoint {
    storage_account_id = azurerm_storage_account.lake.id
    queue_name         = azurerm_storage_queue.snowpipe_risk.name
  }

  depends_on = [azurerm_role_assignment.eventgrid_to_queue]
}

# Snowpipe reads the queue with Snowflake's notification app (a different app from the storage
# integration's; see the risk_notification_app output of infra/snowflake).
resource "azurerm_role_assignment" "snowflake_queue" {
  count                = var.snowflake_queue_app_object_id == "" ? 0 : 1
  scope                = azurerm_storage_queue.snowpipe_risk.id
  role_definition_name = "Storage Queue Data Contributor"
  principal_id         = var.snowflake_queue_app_object_id
  principal_type       = "ServicePrincipal"
}
