# Subscription-wide guards, created once (from dev) via var.subscription_guards.

locals {
  guards     = var.subscription_guards ? { on = true } : {}
  not_scopes = [for rg in var.policy_excluded_rgs : "${data.azurerm_subscription.current.id}/resourceGroups/${rg}"]
}

# Built-in policy: Allowed locations
resource "azurerm_subscription_policy_assignment" "allowed_locations" {
  for_each             = local.guards
  name                 = "s2c-allowed-locations"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  not_scopes           = local.not_scopes
  parameters = jsonencode({
    # sql_location: the mock source DB only (Azure SQL is restricted in var.location for this subscription).
    listOfAllowedLocations = { value = distinct([var.location, var.sql_location, "global"]) }
  })
}

# Built-in policy: Require a tag on resource groups
resource "azurerm_subscription_policy_assignment" "rg_tag_owner" {
  for_each             = local.guards
  name                 = "s2c-rg-tag-owner"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/96670d01-0a4d-4649-9c89-2d3abc0a5025"
  not_scopes           = local.not_scopes
  parameters = jsonencode({
    tagName = { value = "owner" }
  })
}

resource "azurerm_consumption_budget_subscription" "monthly" {
  for_each        = local.guards
  name            = "s2c-monthly-budget"
  subscription_id = data.azurerm_subscription.current.id
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  time_period {
    start_date = var.budget_start
  }

  notification {
    enabled        = true
    threshold      = 50
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThan"
    threshold_type = "Forecasted"
    contact_emails = [var.alert_email]
  }
}
