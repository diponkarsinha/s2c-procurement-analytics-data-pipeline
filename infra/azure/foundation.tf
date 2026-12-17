# Step 5: Key Vault, Log Analytics, alert action group, Data Lake with lifecycle rule.

data "azurerm_client_config" "current" {}

# ---------- Key Vault (RBAC mode, no access policies) ----------
resource "azurerm_key_vault" "main" {
  name                       = "kv-${local.suffix}"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.main.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false # true would block re-creating the vault for 7+ days after a teardown
  tags                       = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_role_assignment" "kv_admin_human" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = var.admin_object_id
}

# The deploying identity (GitHub OIDC app) writes secrets that Terraform manages later.
resource "azurerm_role_assignment" "kv_secrets_deployer" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# ---------- Monitoring ----------
resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  daily_quota_gb      = 1 # cost guard: stop ingesting after 1 GB a day
  tags                = local.tags
}

resource "azurerm_monitor_action_group" "main" {
  name                = "ag-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = "s2c${var.env}"
  tags                = local.tags

  email_receiver {
    name                    = "owner"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }

  # SMS only when both values are set (GitHub secrets ALERT_SMS_COUNTRY_CODE, ALERT_SMS_NUMBER).
  dynamic "sms_receiver" {
    for_each = var.alert_sms_country_code != "" && nonsensitive(var.alert_sms_number != "") ? ["owner"] : []
    content {
      name         = "owner-sms"
      country_code = var.alert_sms_country_code
      phone_number = var.alert_sms_number
    }
  }
}

# ---------- Data Lake (ADLS Gen2) ----------
resource "azurerm_storage_account" "lake" {
  name                            = "sts2c${var.env}"
  location                        = var.location
  resource_group_name             = azurerm_resource_group.main.name
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  access_tier                     = "Hot"
  is_hns_enabled                  = true
  shared_access_key_enabled       = false # Entra ID (RBAC) only, no account keys
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  tags                            = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  lake_zones = toset(["landing", "raw", "quarantine", "archive", "iceberg"]) # iceberg: Snowflake-managed Iceberg history
}

resource "azurerm_storage_container" "zone" {
  for_each              = local.lake_zones
  name                  = each.key
  storage_account_id    = azurerm_storage_account.lake.id
  container_access_type = "private"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_role_assignment" "lake_admin_human" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.admin_object_id
}

# archive/ moves to the cool tier after 30 days
resource "azurerm_storage_management_policy" "lake" {
  storage_account_id = azurerm_storage_account.lake.id

  rule {
    name    = "cool-archive-after-30-days"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["archive/"]
    }
    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than = 30
      }
    }
  }
}

# Blob write/delete logs to Log Analytics (reads left out to keep cost down)
resource "azurerm_monitor_diagnostic_setting" "lake_blob" {
  name                       = "diag-lake-blob"
  target_resource_id         = "${azurerm_storage_account.lake.id}/blobServices/default"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "StorageWrite"
  }
  enabled_log {
    category = "StorageDelete"
  }
}

# Snowflake reads raw/ through its storage integration (SI_S2C_LAKE_<ENV>). The integration's
# service principal is Snowflake's multi-tenant app, already consented in this tenant; its object
# ID comes from the GitHub variable SNOWFLAKE_APP_OBJECT_ID. Reader on raw/ only: Snowflake never
# sees landing/, quarantine/ or archive/, and never writes. Empty ID = no assignment (fresh setup).
resource "azurerm_role_assignment" "snowflake_raw_reader" {
  for_each             = var.snowflake_app_object_id == "" ? toset([]) : toset(["raw"])
  scope                = "${azurerm_storage_account.lake.id}/blobServices/default/containers/${azurerm_storage_container.zone[each.key].name}"
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = var.snowflake_app_object_id
  principal_type       = "ServicePrincipal"
}
