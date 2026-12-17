# Phase 3: lake networking. Two independent switches per environment (envs/{env}.tfvars):
#
#   lake_private_endpoint  a private endpoint for the lake in a small VNet, with its private DNS zone.
#                          Billed by the hour (about 7 EUR a month per endpoint), so one sub-resource
#                          ("blob") by default and on in dev only.
#   lake_firewall          the storage firewall: deny by default; allow trusted Azure services (ADF,
#                          Event Grid, Event Hubs Capture with their managed identities), Snowflake's
#                          VNet subnets and the owner's IP. Free.
#
# Why Snowflake needs subnet rules, not an IP rule: Snowflake runs in the same Azure region as the
# lake, and Azure ignores IP rules for requests from the same region. Its subnet IDs come from
# SYSTEM$GET_SNOWFLAKE_PLATFORM_INFO() (ACCOUNTADMIN only, snowflake/bootstrap.sql step 8) and reach
# Terraform as the GitHub environment variable SNOWFLAKE_SUBNET_IDS.
#
# Writers outside Azure (the source repo's delivery runner, Airflow in the codespace) open a rule for
# their own IP with scripts/lake_firewall.sh and close it afterwards. Terraform does not see those
# short-lived rules as drift that matters: the next apply simply removes a leftover one.

locals {
  # One /24 per environment, so the VNets could be peered later without overlap.
  vnet_cidr = {
    dev  = "10.40.0.0/24"
    test = "10.41.0.0/24"
    prod = "10.42.0.0/24"
  }
}

# ---------- Private endpoint ----------
resource "azurerm_virtual_network" "main" {
  count               = var.lake_private_endpoint ? 1 : 0
  name                = "vnet-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = [local.vnet_cidr[var.env]]
  tags                = local.tags
}

resource "azurerm_subnet" "private_endpoints" {
  count                = var.lake_private_endpoint ? 1 : 0
  name                 = "snet-private-endpoints"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main[0].name
  address_prefixes     = [cidrsubnet(local.vnet_cidr[var.env], 3, 0)] # a /27
}

# One private DNS zone per sub-resource: privatelink.blob.core.windows.net, privatelink.dfs...
resource "azurerm_private_dns_zone" "lake" {
  for_each            = var.lake_private_endpoint ? toset(var.lake_private_endpoint_services) : toset([])
  name                = "privatelink.${each.key}.core.windows.net"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "lake" {
  for_each              = azurerm_private_dns_zone.lake
  name                  = "link-${each.key}-${local.suffix}"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = each.value.name
  virtual_network_id    = azurerm_virtual_network.main[0].id
  registration_enabled  = false
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "lake" {
  for_each            = azurerm_private_dns_zone.lake
  name                = "pe-${each.key}-${azurerm_storage_account.lake.name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints[0].id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-${each.key}"
    private_connection_resource_id = azurerm_storage_account.lake.id
    subresource_names              = [each.key]
    is_manual_connection           = false
  }

  # Adds the endpoint's A record to the zone, so <account>.<service>.core.windows.net resolves to
  # the private IP inside the VNet and to the public IP everywhere else.
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [each.value.id]
  }
}

# ---------- Storage firewall ----------
# Always present; with lake_firewall = false it keeps the account open (default Allow), which is the
# state before this change, so the first apply changes nothing for the pipeline.
resource "azurerm_storage_account_network_rules" "lake" {
  storage_account_id         = azurerm_storage_account.lake.id
  default_action             = var.lake_firewall ? "Deny" : "Allow"
  bypass                     = ["AzureServices", "Logging", "Metrics"]
  ip_rules                   = var.lake_allowed_ips
  virtual_network_subnet_ids = var.snowflake_subnet_ids

  # Resource instance rule: this environment's Data Factory by name, on top of the trusted-services
  # bypass (its Web activity writes quarantine/*.reason.json with the factory's identity).
  private_link_access {
    endpoint_resource_id = azurerm_data_factory.main.id
  }

  lifecycle {
    precondition {
      condition     = !var.lake_firewall || length(var.snowflake_subnet_ids) > 0
      error_message = "lake_firewall needs snowflake_subnet_ids (GitHub variable SNOWFLAKE_SUBNET_IDS), or COPY INTO and Snowpipe stop."
    }
  }
}

# The source repo's delivery identity opens and closes a rule for its runner IP. Network rules are
# part of the account itself, so this needs write on this one storage account (no data access:
# shared keys are off, and data access stays with the data roles).
resource "azurerm_role_assignment" "ingest_lake_firewall" {
  count                = var.lake_firewall && var.ingest_principal_id != "" ? 1 : 0
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Account Contributor"
  principal_id         = var.ingest_principal_id
}
