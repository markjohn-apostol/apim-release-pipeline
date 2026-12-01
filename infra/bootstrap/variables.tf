variable "location" {
  type        = string
  description = "Azure region."
  default     = "eastus"
}

variable "location_short" {
  type        = string
  description = "Short region token used in names."
  default     = "eus"
}

variable "org" {
  type        = string
  description = "Org token for globally unique names (storage account)."
  default     = "mapostol"

  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.org))
    error_message = "org must be 3-12 lowercase letters/digits."
  }
}

variable "github_repo" {
  type        = string
  description = "GitHub repository (owner/name) trusted by the OIDC federated credentials."
  default     = "markjohn-apostol/apim-release-pipeline"

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repo))
    error_message = "github_repo must look like owner/name."
  }
}

variable "budget_amount" {
  type        = number
  description = "Monthly budget (USD) per environment resource group. TODO: confirm the real amount; 100 is a placeholder."
  default     = 100
}

variable "budget_start_date" {
  type        = string
  description = "Budget start, must be the first day of a month (RFC 3339). Not allowed to be in a past month when first created."
  default     = "2026-12-01T00:00:00Z"
}

variable "budget_alert_email" {
  type        = string
  description = "Budget alert recipient. Same value as the APIM publisher email; supply it from a git-ignored local tfvars file. No default so it is never committed."
}

variable "tags" {
  type        = map(string)
  description = "Extra tags (for example costCenter, owner, expiry)."
  default = {
    costCenter = "TODO-set-cost-center"
  }
}
