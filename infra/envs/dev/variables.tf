variable "publisher_name" {
  type        = string
  description = "APIM publisher name. Pipeline: GitHub variable APIM_PUBLISHER_NAME (TF_VAR_publisher_name)."
  default     = "mapostol"
}

variable "publisher_email" {
  type        = string
  description = "APIM publisher email. Pipeline: GitHub variable APIM_PUBLISHER_EMAIL (TF_VAR_publisher_email). Never commit it."
  sensitive   = true
}

variable "admin_source_cidr" {
  type        = string
  description = "CIDR allowed to SSH to the jumpbox, for example 203.0.113.7/32. Pipeline: GitHub secret ADMIN_SOURCE_CIDR."
  sensitive   = true
}

variable "admin_ssh_public_key" {
  type        = string
  description = "SSH public key for the jumpbox. Pipeline: GitHub secret ADMIN_SSH_PUBLIC_KEY."
  sensitive   = true
}

variable "enable_key_vault" {
  type        = bool
  description = "Create the optional Key Vault."
  default     = false
}

variable "enable_jumpbox" {
  type        = bool
  description = "Create the jumpbox VM."
  default     = true
}

# Non-secret, per-environment values supplied from <env>.tfvars.
variable "env" {
  type        = string
  description = "Environment short name."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "org" {
  type        = string
  description = "Org token for globally unique names."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group created by infra/bootstrap."
}

variable "tags" {
  type        = map(string)
  description = "Extra tags."
  default     = {}
}

variable "vnet_address_space" {
  type        = string
  description = "VNet address space."
}

variable "apim_subnet_prefix" {
  type        = string
  description = "snet-apim prefix."
}

variable "jump_subnet_prefix" {
  type        = string
  description = "snet-jump prefix."
}
