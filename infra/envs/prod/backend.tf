# Authentication comes from the environment: ARM_USE_OIDC / ARM_CLIENT_ID / ARM_TENANT_ID / ARM_SUBSCRIPTION_ID
# in the pipeline, or your az login session locally. The storage account is created by infra/bootstrap.
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-eus"
    storage_account_name = "sttfstatemapostoleus" # sttfstate<org>eus, must match infra/bootstrap
    container_name       = "tfstate-prod"
    key                  = "apim.tfstate"
    use_azuread_auth     = true # shared keys are disabled on the account
  }
}
