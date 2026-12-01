variable "env" {
  type        = string
  description = "Environment short name (dev or prod). Used in resource names."

  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env must be dev or prod."
  }
}

variable "location" {
  type        = string
  description = "Azure region."
  default     = "eastus"
}

variable "location_short" {
  type        = string
  description = "Short region token used in resource names (plan convention: eus)."
  default     = "eus"
}

variable "org" {
  type        = string
  description = "Org token for globally unique names (APIM, Key Vault)."

  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.org))
    error_message = "org must be 3-12 lowercase letters/digits."
  }
}

variable "resource_group_name" {
  type        = string
  description = "Existing resource group created by infra/bootstrap (for example rg-apim-dev-eus)."
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to every resource."
  default     = {}
}

# ---------------------------------------------------------------- network
variable "vnet_address_space" {
  type        = string
  description = "VNet address space (dev 10.10.0.0/16, prod 10.20.0.0/16)."
}

variable "apim_subnet_prefix" {
  type        = string
  description = "Prefix for snet-apim (must not be delegated)."
}

variable "jump_subnet_prefix" {
  type        = string
  description = "Prefix for snet-jump."
}

# ------------------------------------------------------------------- APIM
variable "apim_sku_name" {
  type        = string
  description = "Classic APIM SKU. Developer_1 is the demo default (no SLA, internal VNet mode supported)."
  default     = "Developer_1"

  validation {
    condition     = contains(["Developer_1", "Premium_1"], var.apim_sku_name)
    error_message = "Internal VNet injection on the classic tier is supported for Developer and Premium only."
  }
}

variable "publisher_name" {
  type        = string
  description = "APIM publisher name."
}

variable "publisher_email" {
  type        = string
  description = "APIM publisher email. Supply from the environment (GitHub variable APIM_PUBLISHER_EMAIL); never commit it."
  sensitive   = true
}

# --------------------------------------------------------------- monitoring
variable "log_retention_days" {
  type        = number
  description = "Log Analytics and Application Insights retention (days)."
  default     = 30
}

variable "log_daily_cap_gb" {
  type        = number
  description = "Daily ingestion cap (GB) for Log Analytics and Application Insights."
  default     = 0.5
}

variable "appinsights_sampling_percentage" {
  type        = number
  description = "Application Insights sampling percentage (plan: roughly 10-25)."
  default     = 25
}

# ------------------------------------------------------------- Key Vault
variable "enable_key_vault" {
  type        = bool
  description = "Create the optional Key Vault (RBAC mode) and grant the APIM user-assigned identity Key Vault Secrets User."
  default     = false
}

# ---------------------------------------------------------------- jumpbox
variable "enable_jumpbox" {
  type        = bool
  description = "Create the Linux jumpbox VM + public IP + nightly auto-shutdown."
  default     = true
}

variable "admin_source_cidr" {
  type        = string
  description = "CIDR allowed to SSH to the jumpbox (for example 203.0.113.7/32). No default on purpose."
  sensitive   = true

  validation {
    condition     = can(cidrhost(var.admin_source_cidr, 0))
    error_message = "admin_source_cidr must be a valid CIDR, for example 203.0.113.7/32."
  }
}

variable "admin_ssh_public_key" {
  type        = string
  description = "SSH public key (single line, ssh-ed25519 or ssh-rsa) for the jumpbox admin user. No default on purpose."
  sensitive   = true

  validation {
    condition     = can(regex("^ssh-(rsa|ed25519) ", var.admin_ssh_public_key))
    error_message = "admin_ssh_public_key must be an OpenSSH public key beginning with ssh-rsa or ssh-ed25519."
  }
}

variable "jumpbox_admin_username" {
  type        = string
  description = "Admin user name on the jumpbox."
  default     = "azureuser"
}

variable "jumpbox_sku_size" {
  type        = string
  description = "Jumpbox VM size (smallest B-series that fits)."
  default     = "Standard_B2s"
}

variable "jumpbox_shutdown_time" {
  type        = string
  description = "Nightly auto-shutdown time, HHmm."
  default     = "1900"
}

variable "jumpbox_shutdown_timezone" {
  type        = string
  description = "Windows time zone ID for the auto-shutdown schedule."
  default     = "Eastern Standard Time"
}
