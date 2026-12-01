provider "azurerm" {
  # subscription_id / tenant_id / client_id / OIDC settings are read from ARM_* environment variables.
  # Resource providers are registered once by the bootstrap owner (see README); the pipeline identity
  # only has rights on its resource group.
  resource_provider_registrations = "none"

  features {
    api_management {
      purge_soft_delete_on_destroy = true
      recover_soft_deleted         = true
    }
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
  }
}

provider "azapi" {}
