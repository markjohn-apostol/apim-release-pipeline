# APIM platform provisioning (Terraform)

Terraform and GitHub Actions for two Azure API Management demo environments (dev, prod) in East US, implementing
[docs/terraform-apim-provisioning-plan.md](docs/terraform-apim-provisioning-plan.md). Terraform owns the platform; APIOps owns API content.

- APIM **Developer** tier (classic), **internal VNet mode**, no App Gateway/Front Door/custom domains.
- Per environment: VNet + NSGs, Log Analytics + App Insights, APIM + logger + diagnostics, private DNS, Linux jumpbox (SSH from one IP, nightly shutdown), optional Key Vault.
- State: one storage account, one container per environment, Entra ID auth only.
- The repo is **public**: nothing personal or environment-specific is committed (see "What is never committed").

## Layout

```
infra/bootstrap/       run once, locally, by the user (Contributor): RGs, state storage, OIDC identities, budgets. No RBAC.
infra/scripts/         grant-rbac.ps1 (admin, once), smoke-test.sh, plan-summary.sh
infra/modules/platform shared composition of AVM modules
infra/envs/dev|prod    backend, providers, <env>.tfvars (non-secret only)
.github/workflows/     infra-pr.yml, infra-deploy.yml, infra-destroy.yml
```

## Deviations from the plan (and why)

1. **Private DNS**: the plan used one `azure-api.net` zone per VNet. Microsoft now says a zone for the apex `azure-api.net` is **not supported** (it breaks resolution of other `*.azure-api.net` services). The code creates five FQDN-scoped zones per environment (`<apim>.azure-api.net`, `<apim>.portal...`, `.developer`, `.management`, `.scm`), each with an apex `@` A record. [Learn: DNS for internal VNet](https://learn.microsoft.com/azure/api-management/api-management-using-with-internal-vnet#dns-configuration-for-internal-virtual-network-scenarios).
2. **Key Vault** (optional) is a plain `azurerm_key_vault`, not the AVM module: the AVM module is azapi-based and cannot purge/recover soft-deleted vaults, which breaks the plan's "clean teardown".
3. **No RBAC in Terraform**: the user only has Contributor, so every role assignment and the state-RG lock moved to `infra/scripts/grant-rbac.ps1` (admin step). The plan's `Role Based Access Control Administrator` grant to the pipeline identities was dropped. `Key Vault Secrets User` for APIM's identity is an admin step too.
4. `Azure/naming/azurerm` is not used; names are explicit locals following the plan's convention.

## Prerequisites

- Tools: Terraform 1.16.x, Azure CLI, Git. (Optional locally: tflint, checkov.)
- **Bootstrap operator (you)**: **Contributor** on the subscription (enough to create RGs, storage, managed identities, federated credentials, budgets and to register resource providers).
- **An admin** with **Owner** or **User Access Administrator** on the subscription, to run `grant-rbac.ps1` once. (If one person has Owner, that person can do everything; Contributor alone cannot create role assignments or locks.)
- Register resource providers once (Contributor can; the pipeline identities cannot):
  `Microsoft.ApiManagement Microsoft.Network Microsoft.Compute Microsoft.OperationalInsights Microsoft.Insights Microsoft.ManagedIdentity Microsoft.Storage Microsoft.KeyVault Microsoft.DevTestLab Microsoft.Consumption Microsoft.Authorization`
  ```
  az provider register --namespace Microsoft.ApiManagement   # repeat for each
  ```

## One-time bootstrap (order matters)

1. **User, local state.** Sign in yourself (`az login`, `az account set --subscription <id>`), then:
   ```
   cd infra/bootstrap
   copy terraform.tfvars.example bootstrap.auto.tfvars   # git-ignored; set budget_alert_email
   terraform init
   terraform plan
   terraform apply        # review first; creates RGs, storage, containers, identities, federated credentials, budgets
   terraform output       # note tenant_id, subscription_id, github_environment_variables
   ```
   Local state stays in `infra/bootstrap/terraform.tfstate` (git-ignored) for now: you cannot write blobs until step 2.
2. **Admin, RBAC.** Give the admin your Entra object ID (`az ad signed-in-user show --query id -o tsv`) and have them run:
   ```
   az login ; az account set --subscription <id>
   ./infra/scripts/grant-rbac.ps1 -OperatorObjectId <your-object-id>
   ```
   It prompts for confirmation and creates exactly this (hand this table to the admin if they prefer the portal/CLI):

   | Principal | Role | Scope |
   |---|---|---|
   | `id-gh-dev` (user-assigned identity, RG `rg-tfstate-eus`) | Contributor | RG `rg-apim-dev-eus` |
   | `id-gh-dev` | Storage Blob Data Contributor | container `tfstate-dev` of storage account `sttfstatemapostoleus` |
   | `id-gh-prod` | Contributor | RG `rg-apim-prod-eus` |
   | `id-gh-prod` | Storage Blob Data Contributor | container `tfstate-prod` of `sttfstatemapostoleus` |
   | You (bootstrap operator) | Storage Blob Data Contributor | storage account `sttfstatemapostoleus` (shared keys are disabled, so you need the data role to read/write state) |
   | (lock, not a role) | `CanNotDelete` lock `lock-tfstate` | RG `rg-tfstate-eus` |
   | Optional, after an env is applied with `enable_key_vault = true`: `id-apim-<env>-eus` | Key Vault Secrets User | Key Vault `kv-mapostol-<env>-eus` (`-EnableKeyVaultAccess`) |

   Role assignments can take a few minutes to propagate.
3. **User, migrate bootstrap state** (after the admin finished):
   ```
   cd infra/bootstrap
   copy backend.tf.example backend.tf
   terraform init -migrate-state
   ```
   From now on bootstrap changes are always applied by you, never by the pipeline.

## GitHub setup (repo is public)

Create four environments under Settings > Environments, then add secrets/variables **to each environment**:

| Environment | Reviewers | Branch restriction |
|---|---|---|
| `dev-plan`, `prod-plan` | none (used by PR plans and the plan jobs) | none |
| `dev` | you | optional |
| `prod` | you | **deployment branches: `main` only** |

**"Prevent self-review" must stay OFF** on `dev` and `prod`. You are the sole reviewer and also the person who triggers the deploy; with it on, nobody could approve.

Per environment (use the values for that environment; `dev-plan` uses the dev values, `prod-plan` the prod values):

| Kind | Name | Value |
|---|---|---|
| Secret | `AZURE_CLIENT_ID` | `terraform output github_environment_variables` (identity `id-gh-dev` or `id-gh-prod`) |
| Secret | `AZURE_TENANT_ID` | bootstrap output `tenant_id` |
| Secret | `AZURE_SUBSCRIPTION_ID` | bootstrap output `subscription_id` |
| Secret | `ADMIN_SOURCE_CIDR` | your public IP as `x.x.x.x/32` |
| Secret | `ADMIN_SSH_PUBLIC_KEY` | one-line public key (`ssh-ed25519 ...`) |
| Secret | `PLAN_ARTIFACT_PASSPHRASE` | long random string; **same value** in the plan and apply environments of one env (dev-plan and dev; prod-plan and prod) |
| Variable | `APIM_PUBLISHER_EMAIL` | your publisher email |
| Variable | `APIM_PUBLISHER_NAME` | publisher name (workflow passes it as `TF_VAR_publisher_name`; the Terraform default is `mapostol`) |

Notes for a public repo:
- IDs are stored as **secrets** (not variables) so GitHub masks them in logs; resource IDs contain the subscription ID. Public workflow logs and artifacts are readable by anyone.
- Plan artifacts are **encrypted** with `PLAN_ARTIFACT_PASSPHRASE` before upload, because a plan file contains variable values.
- PR comments contain only resource addresses and actions, never IDs or values. `publisher_email`, `admin_source_cidr`, `admin_ssh_public_key` and the jumpbox IP are `sensitive` in Terraform.
- Set **Settings > Actions > General > Fork pull request workflows from outside collaborators > "Require approval for all outside collaborators"**.
- `infra-pr.yml` uses `pull_request` (never `pull_request_target`), minimal `permissions`, and **skips the Azure-authenticated plan for fork PRs** (fork PRs get fmt, validate, tflint, checkov only).
- OIDC federated subjects (created by bootstrap): `repo:markjohn-apostol/apim-release-pipeline:environment:dev|dev-plan|prod|prod-plan`. No client secrets exist.
- Optional: enable branch protection on `main` requiring the `infra-pr` checks.

### What is never committed

No subscription/tenant IDs, emails, IPs or SSH keys. `*.auto.tfvars`, `local.tfvars`, state and plans are git-ignored; only `terraform.tfvars.example` placeholders are committed. `dev.tfvars`/`prod.tfvars` hold non-secret values only. **Placeholders to review:** `costCenter = "TODO-set-cost-center"` in `dev.tfvars`/`prod.tfvars` and the bootstrap `tags` default; budget amount `100` USD; `budget_start_date`.

## Deploy

- **Pull request touching `infra/**`**: fmt, validate, tflint, checkov; then plan for dev and prod (non-fork PRs) with a summary comment. Watch for the warning if a plan destroys or replaces `azurerm_api_management`.
- **Merge to `main`** (`infra-deploy.yml`): plan dev -> **approval in `dev`** -> apply the saved plan + management-plane smoke tests -> plan prod -> **approval in `prod`** -> apply the saved plan + smoke tests. APIM create/VNet changes take 30-60+ minutes (job timeout 120 min; never cancel a running apply).
- Local run (optional): `cd infra/envs/dev; terraform init; terraform plan -var-file=dev.tfvars` with `ARM_SUBSCRIPTION_ID` set and a git-ignored `local.auto.tfvars` (see `infra/envs/terraform.tfvars.example`). The prod environment should be deployed through the pipeline.
- Outputs for APIOps `configuration.<env>.yaml`: `apim_name`, `resource_group_name`, `apim_logger_name`, `key_vault_uri`.

## Destroy

Actions > **infra-destroy** > Run workflow (from `main`): choose `env`, `scope` and type `destroy <env>`. It plans the destroy (see the run summary), waits for approval in the environment, then applies the saved plan.
- `apim_and_vm` (default): only APIM, its DNS records/logger and the jumpbox (the cost drivers). Rebuilding APIM takes about an hour.
- `whole_env`: everything Terraform manages in that env. Log Analytics workspaces are soft-deleted by Azure when removed; recreating the same name soon after may need the workspace purged first.
Bootstrap resources (state, identities, RGs, budgets) are never destroyed by the pipeline. Destroying bootstrap is manual: an admin removes `lock-tfstate` first.

## Reaching APIM through the jumpbox

The gateway and developer portal are internal. The jumpbox (public IP, SSH only from `ADMIN_SOURCE_CIDR`, key auth) is shut down nightly (default 19:00 Eastern); start it first:
```
az vm start -g rg-apim-dev-eus -n vm-jump-dev-eus
terraform output -raw jumpbox_public_ip        # from infra/envs/dev (or az vm list-ip-addresses)
ssh azureuser@<ip>
curl -i https://apim-mapostol-dev-eus.azure-api.net/status-0123456789abcdef
```
Developer portal from your laptop browser: `ssh -D 1080 azureuser@<ip>`, set the browser's SOCKS5 proxy to `localhost:1080` with remote DNS enabled, open `https://apim-mapostol-dev-eus.developer.azure-api.net`. When done: `az vm deallocate -g rg-apim-dev-eus -n vm-jump-dev-eus`. If your IP changes, update the `ADMIN_SOURCE_CIDR` secret and redeploy.

## Things to verify on first real run

- tflint (`tflint-ruleset-azurerm` 0.33.0) and checkov were not run locally; the checkov skip IDs are best effort.
- AVM modules are pre-1.0 and azapi-based; the first plan may show module-specific diffs. APIM AVM `0.10.0` sets `create_before_destroy` on `azurerm_api_management`: a forced replacement would try to create a second instance with the same name and fail, so treat any replace of APIM as a manual rebuild (destroy then apply).
- `snet-apim` has default outbound access enabled (not verified whether classic injection works on a private subnet).
