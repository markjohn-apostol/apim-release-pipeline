output "state_resource_group" {
  description = "Resource group holding the state storage account (backend resource_group_name)."
  value       = module.rg["tfstate"].name
}

output "state_storage_account" {
  description = "State storage account name (backend storage_account_name)."
  value       = local.state_storage_account_name
}

output "state_containers" {
  description = "State container per environment (plus bootstrap)."
  value       = local.state_containers
}

output "tenant_id" {
  description = "Value for the AZURE_TENANT_ID GitHub environment variable."
  value       = data.azurerm_client_config.current.tenant_id
}

output "subscription_id" {
  description = "Value for the AZURE_SUBSCRIPTION_ID GitHub environment variable."
  value       = data.azurerm_client_config.current.subscription_id
}

output "github_environment_variables" {
  description = "Per-environment values for the AZURE_CLIENT_ID GitHub variable (same client ID for <env> and <env>-plan)."
  value = {
    for env in local.environments : env => {
      AZURE_CLIENT_ID = module.gh_identity[env].client_id
      resource_group  = module.rg[env].name
    }
  }
}

output "github_federated_subjects" {
  description = "OIDC subjects trusted per identity."
  value = {
    for env in local.environments : env => [for e in local.github_environments[env] : "repo:${var.github_repo}:environment:${e}"]
  }
}
