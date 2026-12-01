# Terraform Provisioning Plan: Azure API Management Demo (Dev + Prod)

Status: DRAFT, revised to match the user's decisions. This is a planning document; nothing has been deployed.
Purpose: a **company demo environment**. The plan optimizes for **lowest cost and simplicity**, not production hardening.
Implementer: the `apim-provisioner` agent. Its default is Bicep; this plan explicitly selects **Terraform**.

## 1. Summary

- Everything goes in **one subscription in East US**. Dev and Prod each get their own resource group(s) and their own VNet (`10.10.0.0/16` and `10.20.0.0/16`).
- **APIM uses the Developer tier in internal VNet mode** in both environments. It uses the default `*.azure-api.net` hostnames, and those names resolve through a private `azure-api.net` DNS zone linked to each VNet. There is no App Gateway, Front Door, custom domain, zone redundancy or multi-region.
- Testers reach the gateway and portal through a **small Linux jumpbox VM**. It accepts SSH only from the user's IP, shuts down automatically each night, and is deallocated when not in use. The free Bastion Developer SKU is **not available in East US** (see section 4.2).
- Terraform uses **Azure Verified Modules (AVM)**. Its state is kept in one storage account, with one container per environment. CI runs on **GitHub Actions with GitHub-hosted runners**: every PR runs fmt, validate, tflint, checkov and plan, and deployments follow plan, then approve, then apply. Each environment has its own OIDC identity, scoped by RBAC to that environment's resource group(s).
- **Terraform owns the platform and APIOps owns the API content.** APIOps publishes through the ARM management plane (`management.azure.com`), so it works from GitHub-hosted runners even though the gateway is internal.

## 2. Decisions and assumptions

| Topic | Decision |
|-------|----------|
| Subscription | One subscription. RGs: `rg-apim-dev-eus`, `rg-apim-prod-eus`, plus a shared `rg-tfstate-eus` |
| Region | East US |
| APIM tier | **Developer** for both Dev and Prod, internal VNet mode |
| Exposure | Internal only. No App Gateway or Front Door |
| Network | Two non-peered VNets, no hub, firewall or on-prem connection |
| DNS | Private DNS zone `azure-api.net` in each env RG, linked to that env's VNet |
| Domains/certs | None. Default `*.azure-api.net` hostnames |
| Key Vault | **Optional** (`enable_key_vault = false` by default). Turn it on when you need Key Vault-backed named values |
| DR / SLA | DR = rebuild from code (Terraform + APIOps). No SLA, zones or multi-region |
| CI | GitHub Actions, GitHub-hosted runners only |
| Approvals | The user is the sole owner and approver for Prod |
| Modules | Azure Verified Modules wherever one exists |

**About the Developer tier:** it has **no SLA** and runs as a single unit, with no scale-out and no zones. It is meant for non-production use, which is acceptable for a demo. It can later be changed in place to a classic tier such as Premium, with downtime. A move to **Premium v2 (or any v2 tier) needs a new instance**, because no in-place upgrade from classic to v2 exists. That move would mean a new Terraform resource, an APIOps re-publish, and repointing consumers.

## 3. Repository layout

```
infra/
  bootstrap/                 # run once, locally, by the user: state storage, env RGs, OIDC identities, RBAC, budgets
    main.tf  variables.tf  outputs.tf  README.md
  modules/
    platform/                # thin composition of AVM modules, shared by both environments
      main.tf  variables.tf  outputs.tf  versions.tf
  envs/
    dev/   backend.tf  providers.tf  versions.tf  main.tf  dev.tfvars   outputs.tf
    prod/  backend.tf  providers.tf  versions.tf  main.tf  prod.tfvars  outputs.tf
  .tflint.hcl
  .checkov.yaml
.github/workflows/
  infra-pr.yml               # PR: fmt, validate, tflint, checkov, plan dev + prod
  infra-deploy.yml           # main: plan dev -> approve -> apply dev -> plan prod -> approve -> apply prod
  infra-destroy.yml          # manual: tear down an env's APIM/VM to save cost (typed confirmation)
```

Each environment has its own root folder (not a CLI workspace), so each one gets its own state key and identity. The `platform` module removes the duplication; the only per-environment differences live in the `.tfvars` files.

### 3.1 Azure Verified Modules

Pin each module to an exact version (`version = "x.y.z"`) and **check the latest version and its inputs at build time**. AVM modules are still pre-1.0 and their interfaces change between minor versions.

| Purpose | AVM module |
|---------|------------|
| API Management | `Azure/avm-res-apimanagement-service/azurerm` |
| VNet + subnets | `Azure/avm-res-network-virtualnetwork/azurerm` |
| NSG | `Azure/avm-res-network-networksecuritygroup/azurerm` |
| Private DNS zone + VNet link + A records | `Azure/avm-res-network-privatednszone/azurerm` |
| Log Analytics | `Azure/avm-res-operationalinsights-workspace/azurerm` |
| Application Insights | `Azure/avm-res-insights-component/azurerm` |
| Key Vault (optional) | `Azure/avm-res-keyvault-vault/azurerm` |
| User-assigned managed identity | `Azure/avm-res-managedidentity-userassignedidentity/azurerm` |
| Jumpbox VM | `Azure/avm-res-compute-virtualmachine/azurerm` |
| State storage account (bootstrap) | `Azure/avm-res-storage-storageaccount/azurerm` |
| Resource groups (bootstrap) | `Azure/avm-res-resources-resourcegroup/azurerm` |
| Names | `Azure/naming/azurerm` (utility module) |

Resources without an AVM module are written as plain azurerm resources: the RG budgets (`azurerm_consumption_budget_resource_group`), the APIM logger/diagnostic (if the APIM AVM doesn't expose them), and the role assignments. If the APIM AVM can't set `virtual_network_type = "Internal"` together with the subnet at the pinned version, use plain `azurerm_api_management` inside `modules/platform`.

## 4. Architecture

### 4.1 Topology (one per environment; Prod is identical apart from the address ranges)

```mermaid
flowchart LR
  U[Demo user laptop] -- SSH from allow-listed IP only --> JB
  GH[GitHub-hosted runner] -- ARM management.azure.com --> ARM[(Azure Resource Manager)]
  ARM --> APIM
  subgraph VNET["vnet-apim-dev-eus 10.10.0.0/16"]
    subgraph S1["snet-apim 10.10.1.0/24 + NSG"]
      APIM[APIM Developer<br/>internal VNet mode]
    end
    subgraph S2["snet-jump 10.10.2.0/24 + NSG"]
      JB[Linux jumpbox B-series<br/>public IP, auto-shutdown]
    end
  end
  DNS[(Private DNS zone azure-api.net<br/>linked to VNet)] -.-> VNET
  APIM -. diagnostics .-> LAW[Log Analytics + App Insights]
```

| Env | VNet | snet-apim | snet-jump | snet-pe (only if Key Vault uses a PE; not by default) |
|-----|------|-----------|-----------|------------------------------------------------------|
| Dev | `10.10.0.0/16` | `10.10.1.0/24` | `10.10.2.0/24` | `10.10.3.0/24` |
| Prod | `10.20.0.0/16` | `10.20.1.0/24` | `10.20.2.0/24` | `10.20.3.0/24` |

The ranges don't overlap, so the VNets can be peered or connected to a hub later.

**APIM subnet NSG (classic tier, internal mode):** allow inbound `ApiManagement` service tag to port 3443 (management) and `AzureLoadBalancer` to port 6390. Outbound must reach the `Storage`, `Sql`, `AzureKeyVault` and `AzureMonitor` service tags. The VNet-injected classic tier no longer needs a customer-provided public IP. Leave it out for simplicity, and check the exact rule list on the "virtual network injection resources" Learn page at build time.

**Private DNS:** each env RG gets a zone named `azure-api.net` with A records pointing to that env's APIM private IP: `<apim>`, `<apim>.portal`, `<apim>.developer`, `<apim>.management`, `<apim>.scm`. Linking a zone called `azure-api.net` takes over resolution of *every* `*.azure-api.net` name inside that VNet. That is fine here, because each VNet contains only one APIM instance.

### 4.2 How people reach the internal gateway and portal

| Option | Cost | Works in East US? | Notes |
|--------|------|-------------------|-------|
| **Linux jumpbox with public IP, SSH from your IP only** (recommended) | Smallest B-series VM, billed only while running; a static public IP costs a few dollars a month | Yes | Use `curl` on the VM for gateway tests. For the developer portal, open an SSH SOCKS tunnel (`ssh -D 1080`) and point a browser on your laptop at it; DNS lookups go through the VM, so the private names resolve |
| Bastion Developer (free) | Free | **No.** It isn't in the East US region list; it is in East US 2 | Would remove the VM's public IP, but needs the VNet in another region |
| Bastion Basic | Charged hourly while it exists, more than the VM | Yes | Needs `AzureBastionSubnet` (/26) and a public IP. Could be created on demand (`enable_bastion = true`) and destroyed afterwards |
| Windows jumpbox for in-VM browsing | Higher (Windows licence, larger VM) | Yes | Not needed thanks to the SOCKS tunnel |

**Recommendation:** one Linux jumpbox per environment, created with `enable_jumpbox = true`:
- SSH key authentication only.
- NSG allows port 22 only from `var.admin_source_cidr`.
- An auto-shutdown schedule each night.
- `az vm deallocate` when idle.

This is acceptable for a demo. If anyone later requires no public IP at all, switch to Bastion Basic on demand.

### 4.3 What GitHub-hosted runners can and can't reach

- **Terraform and APIOps both work.** They call ARM at `management.azure.com`, which stays public when APIM is in internal mode. The APIOps extractor and publisher use the ARM REST API for APIs, policies, products, named values and backends, not the internal management endpoint. Only the direct management API endpoint, the Git configuration endpoint and the gateway itself are private.
- **The runners can't reach the gateway** (`https://<apim>.azure-api.net`).
- **Recommendation: smoke tests in the pipeline check the management plane only.** Using `az`, they check that:
  - `provisioningState == Succeeded`;
  - `virtualNetworkType == Internal`;
  - a private IP is assigned;
  - the private DNS A records match that private IP;
  - a diagnostic setting exists.

  Gateway tests (`/status-0123456789abcdef` and a sample API) are run by hand from the jumpbox. An optional extra step, `az vm run-command invoke` on the jumpbox to `curl` the gateway, runs only when the VM is running. It goes through ARM, so it works from hosted runners.

## 5. Resources and build order

| # | Created by | Resources |
|---|------------|-----------|
| 1 | bootstrap | `rg-tfstate-eus` + state storage account; `rg-apim-dev-eus`, `rg-apim-prod-eus`; one user-assigned managed identity (UAMI) per env with GitHub federated credentials; role assignments; one budget per env RG |
| 2 | env root | Log Analytics (30-day retention, daily cap) and workspace-based App Insights |
| 3 | env root | VNet, `snet-apim`, `snet-jump`, NSGs |
| 4 | env root | UAMI `id-apim-<env>` for APIM (used for Key Vault access later) |
| 5 | env root (optional) | Key Vault (RBAC mode, public access with firewall off, no private endpoint, purge protection **off** so demo teardown is clean) plus `Key Vault Secrets User` for `id-apim-<env>` |
| 6 | env root | APIM Developer, internal mode, in `snet-apim`, with the UAMI and system-assigned identity, publisher name and email |
| 7 | env root | Private DNS zone `azure-api.net` + VNet link + A records (needs the APIM private IP) |
| 8 | env root | APIM logger → App Insights; diagnostic setting → Log Analytics (`GatewayLogs`, resource-specific tables); App Insights sampling around 10–25% |
| 9 | env root (toggle) | Jumpbox VM + public IP + auto-shutdown schedule |

Terraform does **not** manage APIs, operations, products, policies (including the global policy), named values, backends, subscriptions or developer portal content. APIOps owns those. Terraform outputs the APIM name, RG, logger name and (optionally) the Key Vault URI for the APIOps `configuration.dev.yaml` and `configuration.prod.yaml` files.

## 6. State

- **One storage account** `sttfstate<org>eus` in `rg-tfstate-eus`, with **containers `tfstate-dev` and `tfstate-prod`** and key `apim.tfstate`.
- Hardening, all of it cheap and simple:
  - `shared_access_key_enabled = false` (Entra ID auth only, via `use_azuread_auth = true` in the backend);
  - no public blob access;
  - TLS 1.2;
  - blob versioning and 14-day soft delete;
  - a `CanNotDelete` lock on `rg-tfstate-eus`.

  Keep the public endpoint, because GitHub-hosted runners have changing IPs.
- **Isolation:** each env identity gets `Storage Blob Data Contributor` scoped to **its own container only**, so the dev identity can't read prod state.
- **Locking** uses the azurerm backend's built-in blob leases, so there is nothing to configure.
- **Bootstrap:** the user runs `infra/bootstrap` locally once (`az login`, with local state). It needs Owner or User Access Administrator on the subscription to create role assignments. Afterwards, add a backend block that points at a `tfstate-bootstrap` container and run `terraform init -migrate-state`. Changes to bootstrap are always applied by the user, never by the pipeline.

## 7. Providers, naming, tags

- `required_version` pinned to the minor version you adopt. `azurerm ~> 4.x` (pin the minor at build time). `azapi` only if a gap shows up. Commit `.terraform.lock.hcl` with `linux_amd64` and `windows_amd64` hashes.
- Provider features for the demo (clean teardown and name reuse):

```hcl
features {
  api_management { purge_soft_delete_on_destroy = true,  recover_soft_deleted = true }
  key_vault      { purge_soft_delete_on_destroy = true,  recover_soft_deleted_key_vaults = true }
}
```

- Naming: `<type>-apim-<env>-eus`, for example `vnet-apim-dev-eus`, `log-apim-prod-eus`, `id-apim-dev-eus`, `vm-jump-dev-eus`. APIM and Key Vault names are global, so add an org token: `apim-<org>-dev-eus`, `kv-<org>-dev-eus`.
- Tags: `env`, `workload=apim-demo`, `owner`, `managedBy=terraform`, `costCenter`, `expiry` (optional, for demo housekeeping).

## 8. Pipeline (GitHub Actions)

### 8.1 Identities and OIDC

| Identity (bootstrap) | Federated credential subjects | RBAC |
|----------------------|-------------------------------|------|
| `id-gh-dev` | `repo:<owner>/<repo>:environment:dev`, `repo:<owner>/<repo>:environment:dev-plan` | `Contributor` + `Role Based Access Control Administrator` (with a condition that limits it to `Key Vault Secrets User`) on `rg-apim-dev-eus`; `Storage Blob Data Contributor` on `tfstate-dev` |
| `id-gh-prod` | `...:environment:prod`, `...:environment:prod-plan` | Same as dev, but on `rg-apim-prod-eus` and `tfstate-prod` |

- There are no client secrets. The workflows use `azure/login` with `client-id`, `tenant-id` and `subscription-id` stored as non-secret environment variables, plus `permissions: id-token: write`.
- The GitHub environments are `dev-plan` and `prod-plan` (no reviewers, used for PR plans) and `dev` and `prod` (reviewers, used for applies).
- Plan and apply share one identity per environment. That keeps things simple for a single owner. The trade-off is that anyone who can edit workflows could misuse the plan environment, which is acceptable here.

### 8.2 Flow

1. **PR (`infra-pr.yml`):**
   - `terraform fmt -check -recursive`;
   - `terraform validate` for each env;
   - `tflint` with the azurerm ruleset;
   - `checkov`, with a baseline and commented skips for accepted demo trade-offs such as no Developer-tier SLA, the public IP on the jumpbox and public Key Vault access;
   - `terraform plan` for dev and prod, with the summary posted to the PR.
2. **Main (`infra-deploy.yml`):**
   1. Plan dev with `-out=tfplan` and upload it as an artifact.
   2. **Approve** in the `dev` environment.
   3. Apply that saved plan, then run the management-plane smoke tests.
   4. Plan prod and upload it as an artifact.
   5. **Approve** in the `prod` environment.
   6. Apply that saved plan, then run the smoke tests.
3. **Settings:**
   - `concurrency: tf-<env>`;
   - job `timeout-minutes: 120` and Terraform APIM `timeouts { create/update/delete = "3h" }`, because Developer-tier create and VNet changes take **30–60+ minutes**;
   - never cancel an apply that is running.
4. **Approvals:**
   - The `dev` and `prod` environments list the user as the required reviewer.
   - **Leave "Prevent self-review" off.** If it is on, a single person can't approve a deployment they triggered.
   - Restrict `prod` to the `main` branch.
5. **Destroy (`infra-destroy.yml`, manual):**
   - inputs are `env` and a typed confirmation;
   - it runs in the protected environment;
   - it can target only the APIM instance and the VM (`-target`) to save cost, or the whole env.

## 9. APIM gotchas (demo-relevant)

- **Slow operations:** creating the instance, changing its VNet settings or changing its tier takes 30–60+ minutes. Budget for this in demo preparation.
- **No stop button:** a Developer-tier APIM can't be paused. The only way to save cost is to destroy it and rebuild it from code, which takes about an hour.
- **Soft delete:** a deleted APIM instance is held for 48 hours and its name stays reserved. With `purge_soft_delete_on_destroy = true`, destroy purges it so the name can be reused at once.
- **Network changes** such as switching the VNet mode or subnet cause downtime and give APIM a new private IP. Terraform updates the DNS A records in the same apply, because they reference the APIM output.
- **Tier changes:** moving from Developer to a v2 tier means a new instance (see section 2). The PR summary should flag any plan that destroys or replaces `azurerm_api_management`.
- **Boundary:** Terraform never declares `azurerm_api_management_api*`, `_product`, `_policy`, `_named_value` or `_backend` resources. APIOps owns them.

## 10. Cost notes (relative; confirm in the Azure Pricing Calculator)

| Item | Relative cost | How to reduce |
|------|---------------|---------------|
| **APIM Developer x2** | **Largest.** A fixed monthly charge per instance that applies whether it's used or not | Destroy APIM in an env between demos and rebuild it from code. Or run only Dev between demos and build Prod just before a demo |
| **Jumpbox VMs** | Small while running; near zero when deallocated (the disk and static IP still cost a little) | Nightly auto-shutdown; `az vm deallocate`; `enable_jumpbox = false` when not needed |
| **Log Analytics / App Insights ingestion** | Usually small; grows with gateway logs | Daily cap (e.g. 0.5 GB), 30-day retention, App Insights sampling around 10–25%, `GatewayLogs` only |
| Key Vault, private DNS, VNet, NSG, storage | Negligible | n/a |
| Bastion Basic (only if chosen instead of the jumpbox) | Hourly, more than a small VM | Create on demand and delete afterwards |

**Budgets:** bootstrap creates one `azurerm_consumption_budget_resource_group` per env RG, sending alerts at 50%, 80% and 100% (actual) and 100% (forecast) to the user's email.

## 11. Phased rollout

| Phase | Work | Files |
|-------|------|-------|
| 1. Bootstrap | State account and containers, env RGs, OIDC identities and federated credentials, RBAC, budgets; GitHub environments set up | `infra/bootstrap/*` |
| 2. CI | PR workflow (fmt, validate, tflint, checkov, plan) | `.github/workflows/infra-pr.yml`, `infra/.tflint.hcl`, `infra/.checkov.yaml` |
| 3. Dev platform | `modules/platform` (Log Analytics, App Insights, VNet, NSGs, UAMI, APIM internal, DNS, diagnostics, jumpbox); deploy workflow with the dev stage | `infra/modules/platform/*`, `infra/envs/dev/*`, `.github/workflows/infra-deploy.yml` |
| 4. Verify + hand-off | Gateway test from the jumpbox; wire outputs into APIOps dev config; publish a sample API through APIOps | `infra/envs/dev/outputs.tf`, APIOps `configuration.dev.yaml` |
| 5. Prod | `infra/envs/prod/*`, prod stage in the deploy workflow; destroy workflow | `infra/envs/prod/*`, `.github/workflows/infra-destroy.yml` |

## 12. Risks (demo-scoped)

| Risk | Mitigation |
|------|------------|
| A Developer-tier outage or slow rebuild during a demo | Build and test at least a day before; there's no SLA |
| An AVM interface changes or lacks an APIM internal-mode input | Pin exact versions; fall back to plain azurerm inside `modules/platform` |
| SSH port exposed on the jumpbox | Allow only the user's IP, key auth only, auto-shutdown; switch to Bastion Basic if policy forbids it |
| Forgotten running resources | Budgets, nightly VM shutdown, destroy workflow |
| Same identity for plan and apply | Single-owner demo; PR plan environments are non-reviewed but limited to their own env's RG |

## 13. Open questions that block building

1. **GitHub repo owner/name and visibility/plan.** The OIDC federated subjects need the exact `owner/repo`. Required reviewers on environments in a **private** repo depend on the GitHub plan, so confirm the plan supports them (public repos are fine on every plan).
2. **Org token for global names** (APIM, Key Vault, storage account), e.g. `acme` → `apim-acme-dev-eus`, `sttfstateacmeeus`.
3. **APIM publisher name and email** (required fields), plus the **budget amount per RG and the alert email**.
4. **Admin source IP/CIDR and SSH public key** for the jumpbox NSG rule and VM login. These can be supplied as pipeline variables.
5. **Bootstrap permissions:** confirm the user has Owner (or Contributor plus User Access Administrator) on the subscription to run bootstrap locally.

Not blocking: if the region could be **East US 2**, the free Bastion Developer SKU would replace the jumpbox's public IP.

## 14. References

- v2 tiers (no in-place upgrade from classic, v2 feature set): https://learn.microsoft.com/en-us/azure/api-management/v2-service-tiers-overview
- Feature comparison across tiers (Developer: no SLA): https://learn.microsoft.com/en-us/azure/api-management/api-management-features
- APIM in an internal VNet (classic tiers, DNS records): https://learn.microsoft.com/en-us/azure/api-management/api-management-using-with-internal-vnet
- VNet injection resource requirements (NSG rules, subnet, public IP): https://learn.microsoft.com/en-us/azure/api-management/virtual-network-injection-resources
- APIM soft delete: https://learn.microsoft.com/en-us/azure/api-management/soft-delete
- Bastion SKU comparison and Developer SKU regions (East US not listed; East US 2 listed): https://learn.microsoft.com/en-us/azure/bastion/bastion-sku-comparison
- Bastion quickstart incl. Developer SKU: https://learn.microsoft.com/en-us/azure/bastion/quickstart-developer-sku
- Terraform state in Azure Storage: https://learn.microsoft.com/en-us/azure/developer/terraform/store-state-in-azure-storage
- GitHub Actions OIDC to Azure: https://learn.microsoft.com/en-us/azure/developer/github/connect-from-azure-openid-connect
- APIOps: https://learn.microsoft.com/en-us/azure/architecture/example-scenario/devops/automated-api-deployments-apiops
- Azure Verified Modules (Terraform index): https://azure.github.io/Azure-Verified-Modules/indexes/terraform/
- APIM pricing: https://azure.microsoft.com/pricing/details/api-management/

During this revision I re-checked only the v2 tiers overview and the Bastion SKU comparison. Check the NSG rules, the AVM module inputs and versions, and the GitHub environment-reviewer plan limits at build time.
