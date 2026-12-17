variable "snowflake_organization" {
  description = "Organization part of the account identifier (from a GitHub secret / local env, never in code)."
  type        = string
}

variable "snowflake_account" {
  description = "Account part of the account identifier."
  type        = string
}

variable "snowflake_private_key" {
  description = "SVC_TERRAFORM private key (PEM)."
  type        = string
  sensitive   = true
}

variable "azure_tenant_id" {
  description = "Entra tenant of the data lake, for the storage integration."
  type        = string
}

variable "public_keys" {
  description = "RSA public keys (body only) of the service users: dbt, airflow."
  type        = map(string)
}

variable "envs" {
  description = "One database per environment; the lake account that feeds it."
  type = map(object({
    database = string
    lake     = string
  }))
  default = {
    dev  = { database = "S2C_DEV", lake = "sts2cdev" }
    test = { database = "S2C_TEST", lake = "sts2ctest" }
    prod = { database = "S2C", lake = "sts2cprod" }
  }
}

variable "warehouse_size" {
  type    = string
  default = "XSMALL"
}

variable "stream_envs" {
  description = "Environments that get the risk stream objects (schema, notification integration, grants). Add prod on promotion."
  type        = list(string)
  default     = ["dev", "test"]
}

variable "security_envs" {
  description = "Environments that get the regional reporter roles (row access by region). Add prod on promotion."
  type        = list(string)
  default     = ["dev", "test"]
}
