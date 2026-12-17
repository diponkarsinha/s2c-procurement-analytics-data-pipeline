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
  default     = 30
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
