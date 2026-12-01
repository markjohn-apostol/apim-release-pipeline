# Bootstrap: run ONCE, locally, by a human with Contributor on the subscription.
# Creates the Terraform state storage, the per-environment resource groups, one OIDC identity per environment
# (with federated credentials) and a budget per environment resource group.
# It creates NO role assignments and NO locks (both need Microsoft.Authorization/*/write, which Contributor lacks).
# Those are made once by a subscription Owner / User Access Administrator using infra/scripts/grant-rbac.ps1.
# The pipeline never applies this folder.

terraform {
  required_version = "~> 1.16.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.81.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
  }
}

provider "azurerm" {
  # Subscription comes from ARM_SUBSCRIPTION_ID or your az login context. No IDs are committed.
  features {}
}

provider "azapi" {}

data "azurerm_client_config" "current" {}

locals {
  suffix = var.location_short

  # Resource groups: shared state/identity RG plus one per environment.
  resource_groups = {
    tfstate = "rg-tfstate-${local.suffix}"
    dev     = "rg-apim-dev-${local.suffix}"
    prod    = "rg-apim-prod-${local.suffix}"
  }

  environments = toset(["dev", "prod"])

  # GitHub environments whose OIDC tokens each identity trusts (plan: environment + <environment>-plan).
  # Jobs that declare `environment: X` get the subject repo:<owner>/<repo>:environment:X. No pull_request subject is
  # needed because PR plans run in the <env>-plan environments.
  github_environments = {
    dev  = ["dev", "dev-plan"]
    prod = ["prod", "prod-plan"]
  }

  state_storage_account_name = "sttfstate${var.org}${local.suffix}"

  state_containers = {
    dev       = "tfstate-dev"
    prod      = "tfstate-prod"
    bootstrap = "tfstate-bootstrap"
  }

  tags = merge(var.tags, {
    workload  = "apim-demo"
    managedBy = "terraform"
  })
}

# ---------------------------------------------------------------- resource groups
module "rg" {
  source   = "Azure/avm-res-resources-resourcegroup/azurerm"
  version  = "0.5.0"
  for_each = local.resource_groups

  name             = each.value
  location         = var.location
  enable_telemetry = false
  tags             = merge(local.tags, each.key == "tfstate" ? { env = "shared" } : { env = each.key })
}

# ---------------------------------------------------------------- OIDC identities (no client secrets)
module "gh_identity" {
  source   = "Azure/avm-res-managedidentity-userassignedidentity/azurerm"
  version  = "0.6.0"
  for_each = local.environments

  name                = "id-gh-${each.key}"
  location            = var.location
  resource_group_name = module.rg["tfstate"].name # outside the env RG so a pipeline identity cannot edit itself
  enable_telemetry    = false
  tags                = merge(local.tags, { env = each.key })

  federated_identity_credentials = {
    for gh_env in local.github_environments[each.key] : gh_env => {
      name     = "gh-${gh_env}"
      issuer   = "https://token.actions.githubusercontent.com"
      audience = ["api://AzureADTokenExchange"]
      subject  = "repo:${var.github_repo}:environment:${gh_env}"
    }
  }
}

# ---------------------------------------------------------------- state storage
module "state_storage" {
  source  = "Azure/avm-res-storage-storageaccount/azurerm"
  version = "0.11.0"

  name             = local.state_storage_account_name
  location         = var.location
  parent_id        = module.rg["tfstate"].resource_id
  enable_telemetry = false
  tags             = merge(local.tags, { env = "shared" })

  account_kind     = "StorageV2"
  account_sku_name = "Standard_LRS" # demo: cheapest; versioning + soft delete cover accidental loss

  # Entra ID auth only. The public endpoint stays reachable because GitHub-hosted runner IPs change (plan section 6).
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  public_network_access_enabled   = true
  network_rules                   = null

  blob_properties = {
    versioning_enabled = true
    delete_retention_policy = {
      enabled = true
      days    = 14
    }
    container_delete_retention_policy = {
      enabled = true
      days    = 14
    }
  }

  containers = {
    dev = {
      name = local.state_containers.dev
    }
    prod = {
      name = local.state_containers.prod
    }
    bootstrap = {
      name = local.state_containers.bootstrap
    }
  }
}

# ---------------------------------------------------------------- budgets
resource "azurerm_consumption_budget_resource_group" "env" {
  for_each = local.environments

  name              = "budget-apim-${each.key}-${local.suffix}"
  resource_group_id = module.rg[each.key].resource_id
  amount            = var.budget_amount
  time_grain        = "Monthly"

  time_period {
    start_date = var.budget_start_date
  }

  notification {
    enabled        = true
    threshold      = 50
    operator       = "GreaterThanOrEqualTo"
    threshold_type = "Actual"
    contact_emails = [var.budget_alert_email]
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThanOrEqualTo"
    threshold_type = "Actual"
    contact_emails = [var.budget_alert_email]
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThanOrEqualTo"
    threshold_type = "Actual"
    contact_emails = [var.budget_alert_email]
  }

  notification {
    enabled        = true
    threshold      = 100
    operator       = "GreaterThanOrEqualTo"
    threshold_type = "Forecasted"
    contact_emails = [var.budget_alert_email]
  }
}
