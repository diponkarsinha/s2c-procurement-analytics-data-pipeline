variable "env" {
  description = "Environment name: dev, test or prod."
  type        = string
  validation {
    condition     = contains(["dev", "test", "prod"], var.env)
    error_message = "env must be dev, test or prod."
  }
}

variable "location" {
  description = "Azure region. West Europe is closed to new subscriptions; policy allows only this one."
  type        = string
  default     = "switzerlandnorth"
}

variable "owner" {
  description = "Value of the owner tag."
  type        = string
  default     = "diponkar"
}

variable "alert_email" {
  description = "Where budget alerts go. Set with TF_VAR_alert_email (GitHub secret in CI), never in a tfvars file."
  type        = string
  sensitive   = true
}

variable "subscription_guards" {
  description = "Create subscription-wide policy and budget. True in dev only, so they exist once."
  type        = bool
  default     = false
}

variable "monthly_budget" {
  description = "Monthly subscription budget in the billing currency."
  type        = number
  default     = 10
}

variable "budget_start" {
  description = "First day of the budget period (first of a month, RFC 3339)."
  type        = string
  default     = "2026-12-01T00:00:00Z"
}

variable "policy_excluded_rgs" {
  description = "Resource groups of other projects that the S2C policies must not touch."
  type        = list(string)
  default     = []
}

variable "admin_object_id" {
  description = "Entra object ID of the human admin (Key Vault Administrator, lake data access). Set with TF_VAR_admin_object_id."
  type        = string
}

variable "snowflake_app_object_id" {
  description = "Entra object ID of Snowflake's storage-integration app (service principal). Set with TF_VAR_snowflake_app_object_id; empty skips the role."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Log Analytics retention in days (30 is the free-included minimum)."
  type        = number
  default     = 30
}

variable "create_sql_source" {
  description = "Create the mock source database (one for all environments; true only in dev)."
  type        = bool
  default     = false
}

variable "sql_source_server" {
  description = "FQDN of the mock source SQL server, for environments that do not create it."
  type        = string
  default     = ""
}

variable "sql_location" {
  description = "Region of the mock source database. Azure SQL provisioning is restricted for this subscription in switzerlandnorth (and nearby EU regions); swedencentral is available."
  type        = string
  default     = "swedencentral"
}

variable "ingest_principal_id" {
  description = "Object id of the source repo's delivery identity (gh-s2c-ingest). It opens a firewall rule for its runner IP on the mock source server, then removes it."
  type        = string
  default     = ""
}

variable "airflow_principal_id" {
  description = "Object id of the identity Airflow runs as in Azure (managed identity on Container Instances). Empty in the codespace."
  type        = string
  default     = ""
}

variable "alert_sms_country_code" {
  description = "Country calling code for alert SMS, digits only (for example 420). From a GitHub secret; empty = no SMS."
  type        = string
  default     = ""
}

variable "alert_sms_number" {
  description = "Phone number for alert SMS, without country code. From a GitHub secret, never in code."
  type        = string
  default     = ""
  sensitive   = true
}

variable "run_eventhub" {
  description = "Create the Event Hubs namespace (Standard, 1 TU, Capture) for a risk stream test. Billed by the hour: switch off after the test."
  type        = bool
  default     = false
}

variable "snowflake_queue_app_object_id" {
  description = "Object id of Snowflake's notification-integration app (Snowpipe reads the risk queue). Empty until consented."
  type        = string
  default     = ""
}

variable "snowflake_iceberg_writer" {
  description = "Let Snowflake's app write to the lake's iceberg/ container (external volume for Iceberg history). Switch on after bootstrap step 7."
  type        = bool
  default     = false
}

variable "run_api" {
  description = "Create the mock Ariba requests API (Azure Functions, Flex Consumption). Billed per execution with a free grant: idle costs nothing."
  type        = bool
  default     = false
}

variable "lake_private_endpoint" {
  description = "Create a private endpoint for the lake in a small VNet. Billed by the hour (about 7 EUR a month per sub-resource)."
  type        = bool
  default     = false
}

variable "lake_private_endpoint_services" {
  description = "Lake sub-resources that get a private endpoint (blob, dfs, queue). Each one is billed separately."
  type        = list(string)
  default     = ["blob"]
  validation {
    condition     = alltrue([for s in var.lake_private_endpoint_services : contains(["blob", "dfs", "queue"], s)])
    error_message = "Allowed: blob, dfs, queue."
  }
}

variable "lake_firewall" {
  description = "Deny public access to the lake except trusted Azure services, Snowflake's subnets and lake_allowed_ips."
  type        = bool
  default     = false
}

variable "lake_allowed_ips" {
  description = "Public IPs (no CIDR smaller than /30) allowed through the lake firewall, e.g. the owner's. From the GitHub secret LAKE_ALLOWED_IPS (JSON list), never in a tfvars file."
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "snowflake_subnet_ids" {
  description = "Snowflake's Azure VNet subnet IDs from SYSTEM$GET_SNOWFLAKE_PLATFORM_INFO() (bootstrap step 8). From the GitHub variable SNOWFLAKE_SUBNET_IDS (JSON list)."
  type        = list(string)
  default     = []
}
