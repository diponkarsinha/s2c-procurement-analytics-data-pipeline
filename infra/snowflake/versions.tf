terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    snowflake = {
      source  = "snowflakedb/snowflake"
      version = "~> 2.25"
    }
  }

  # Same state storage as Azure, its own key:
  # terraform init -backend-config=../azure/envs/backend.hcl -backend-config="key=snowflake.tfstate"
  backend "azurerm" {}
}

# Key-pair login as SVC_TERRAFORM (created once by bootstrap.sql). No password.
# The key comes from a file locally and from a GitHub secret in CI (TF_VAR_snowflake_private_key).
provider "snowflake" {
  organization_name = var.snowflake_organization
  account_name      = var.snowflake_account
  user              = "SVC_TERRAFORM"
  role              = "TERRAFORM_ADMIN"
  authenticator     = "SNOWFLAKE_JWT"
  private_key       = var.snowflake_private_key

  # Only the preview resources used here.
  preview_features_enabled = ["snowflake_storage_integration_azure_resource", "snowflake_notification_integration_inbound_azure_storage_queue_resource"]
}
