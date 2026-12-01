<#
.SYNOPSIS
  One-time admin step: every role assignment and the state-RG lock for this repo.
  Run by a subscription Owner or User Access Administrator (the bootstrap operator only has Contributor).

.DESCRIPTION
  Run AFTER the user bootstrap (infra/bootstrap) has been applied, so the resource groups, storage account,
  containers and identities exist. Requires: az login (as the admin) and `az account set` to the target subscription.
  Safe to re-run. Never deletes anything. Makes no change to Azure unless you run it.

  Role assignments created (also listed in README.md):
    id-gh-dev   Contributor                    rg-apim-dev-eus
    id-gh-dev   Storage Blob Data Contributor  container tfstate-dev
    id-gh-prod  Contributor                    rg-apim-prod-eus
    id-gh-prod  Storage Blob Data Contributor  container tfstate-prod
    <operator>  Storage Blob Data Contributor  state storage account
  Lock: CanNotDelete on rg-tfstate-eus.
  Optional (-EnableKeyVaultAccess, after the env has been applied with enable_key_vault = true):
    id-apim-<env>-eus  Key Vault Secrets User  kv-<org>-<env>-eus

.PARAMETER OperatorObjectId
  Entra object ID of the person who runs the bootstrap/migrates state (az ad user show --id <upn> --query id -o tsv).

.EXAMPLE
  ./grant-rbac.ps1 -OperatorObjectId 00000000-0000-0000-0000-000000000000
  ./grant-rbac.ps1 -OperatorObjectId <id> -EnableKeyVaultAccess -Environments dev
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OperatorObjectId,
  [string]$Org = 'mapostol',
  [string]$LocationShort = 'eus',
  [string[]]$Environments = @('dev', 'prod'),
  [switch]$EnableKeyVaultAccess
)

$ErrorActionPreference = 'Stop'

$account = az account show -o json | ConvertFrom-Json
Write-Host "Target subscription: $($account.name) ($($account.id)); tenant $($account.tenantId); signed in as $($account.user.name)"
$answer = Read-Host 'Continue? (yes/no)'
if ($answer -ne 'yes') { throw 'Aborted.' }

$sub = $account.id
$stateRg = "rg-tfstate-$LocationShort"
$storage = "sttfstate$Org$LocationShort"
$storageId = "/subscriptions/$sub/resourceGroups/$stateRg/providers/Microsoft.Storage/storageAccounts/$storage"

function New-Assignment($principalId, $principalType, $role, $scope) {
  Write-Host "  $role -> $principalId on $scope"
  az role assignment create --assignee-object-id $principalId --assignee-principal-type $principalType `
    --role $role --scope $scope --only-show-errors -o none
  if ($LASTEXITCODE -ne 0) { throw "Role assignment failed: $role on $scope" }
}

Write-Host 'Operator (state access, Entra ID auth only):'
New-Assignment $OperatorObjectId 'User' 'Storage Blob Data Contributor' $storageId

foreach ($env in $Environments) {
  Write-Host "Environment ${env}:"
  $principal = az identity show -g $stateRg -n "id-gh-$env" --query principalId -o tsv
  if (-not $principal) { throw "Identity id-gh-$env not found in $stateRg. Run infra/bootstrap first." }
  New-Assignment $principal 'ServicePrincipal' 'Contributor' "/subscriptions/$sub/resourceGroups/rg-apim-$env-$LocationShort"
  New-Assignment $principal 'ServicePrincipal' 'Storage Blob Data Contributor' "$storageId/blobServices/default/containers/tfstate-$env"

  if ($EnableKeyVaultAccess) {
    $apimPrincipal = az identity show -g "rg-apim-$env-$LocationShort" -n "id-apim-$env-$LocationShort" --query principalId -o tsv
    $kvId = az keyvault show -g "rg-apim-$env-$LocationShort" -n "kv-$Org-$env-$LocationShort" --query id -o tsv
    if (-not $apimPrincipal -or -not $kvId) { throw "APIM identity or Key Vault for $env not found. Apply the env with enable_key_vault = true first." }
    New-Assignment $apimPrincipal 'ServicePrincipal' 'Key Vault Secrets User' $kvId
  }
}

Write-Host "Lock on ${stateRg}:"
az lock create --name lock-tfstate --lock-type CanNotDelete --resource-group $stateRg --only-show-errors -o none
if ($LASTEXITCODE -ne 0) { throw 'Lock creation failed.' }

Write-Host 'Done. Tell the operator to migrate the bootstrap state (README step).'
