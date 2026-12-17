# Mock source system: an "SAP" goods-receipts table in Azure SQL.
# It stands in for ONE external system, so it is created once (dev stack, create_sql_source = true);
# every environment's Data Factory reads it with its own managed identity.
# Free offer: 100,000 vCore seconds and 32 GB a month, auto-pause when the allowance is used.

resource "azurerm_mssql_server" "source" {
  count                         = var.create_sql_source ? 1 : 0
  name                          = "sql-s2c-mocksource"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = var.sql_location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = true
  tags                          = merge(local.tags, { role = "mock-source" })

  # Entra ID only: no SQL logins, no password anywhere.
  azuread_administrator {
    login_username              = "s2c-sql-admin"
    object_id                   = var.admin_object_id
    azuread_authentication_only = true
  }

  # The allowed-locations policy must list sql_location before the server is created.
  depends_on = [azurerm_subscription_policy_assignment.allowed_locations]

  # Holds the source data the pipelines read: deleting it must be a deliberate code change.
  lifecycle {
    prevent_destroy = true
  }
}

# Lets Azure-hosted callers in (Data Factory, GitHub runners, the codespace). Tightened in Phase 3.
resource "azurerm_mssql_firewall_rule" "azure_services" {
  count            = var.create_sql_source ? 1 : 0
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.source[0].id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# GitHub-hosted runners do not always run on Azure IPs, so AllowAzureServices is not enough.
# The delivery workflow adds a rule for its own IP and always deletes it at the end.
# Built-in role (Terraform's identity may assign roles, not define custom ones), scoped to this one server:
# it manages server settings such as firewall rules, but gives no access to the data.
resource "azurerm_role_assignment" "ingest_sql_firewall" {
  count                = var.create_sql_source && var.ingest_principal_id != "" ? 1 : 0
  scope                = azurerm_mssql_server.source[0].id
  role_definition_name = "SQL Server Contributor"
  principal_id         = var.ingest_principal_id
  principal_type       = "ServicePrincipal"
}

# azurerm has no free-offer setting, so the database is created with azapi
# (Microsoft.Sql/servers/databases@2025-01-01, useFreeLimit + freeLimitExhaustionBehavior).
resource "azapi_resource" "source_db" {
  count     = var.create_sql_source ? 1 : 0
  type      = "Microsoft.Sql/servers/databases@2025-01-01"
  name      = "sqldb-s2c-source"
  parent_id = azurerm_mssql_server.source[0].id
  location  = var.sql_location
  tags      = merge(local.tags, { role = "mock-source" })

  body = {
    sku = { name = "GP_S_Gen5", tier = "GeneralPurpose", family = "Gen5", capacity = 2 }
    properties = {
      useFreeLimit                = true
      freeLimitExhaustionBehavior = "AutoPause"
      maxSizeBytes                = 34359738368 # 32 GB, the free allowance
    }
  }
}

locals {
  sql_source_fqdn = var.create_sql_source ? azurerm_mssql_server.source[0].fully_qualified_domain_name : var.sql_source_server
}
