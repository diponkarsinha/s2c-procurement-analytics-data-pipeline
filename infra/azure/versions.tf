terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # Only for settings azurerm does not expose yet (Azure SQL free offer).
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
    # time_sleep: wait for a new role assignment to take effect (Azure RBAC is eventually consistent).
    time = {
      source  = "hashicorp/time"
      version = "~> 0.14"
    }
  }

  # Partial config: names come from envs/backend.hcl, the key per environment:
  # terraform init -backend-config=envs/backend.hcl -backend-config="key=azure-dev.tfstate"
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    storage {
      # Terraform manages the lake through Azure Resource Manager only. Without this, refreshing a
      # storage account also calls its data plane (queue and static-website properties), which the
      # lake firewall refuses from a GitHub runner. Nothing here sets those data-plane properties.
      data_plane_available = false
    }
  }
  storage_use_azuread = true
}

provider "azapi" {}
