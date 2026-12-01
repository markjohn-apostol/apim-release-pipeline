data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "this" {
  name = var.resource_group_name
}

locals {
  suffix = "${var.env}-${var.location_short}"
  rg_id  = data.azurerm_resource_group.this.id

  names = {
    law       = "log-apim-${local.suffix}"
    appi      = "appi-apim-${local.suffix}"
    vnet      = "vnet-apim-${local.suffix}"
    nsg_apim  = "nsg-apim-${local.suffix}"
    nsg_jump  = "nsg-jump-${local.suffix}"
    id_apim   = "id-apim-${local.suffix}"
    apim      = "apim-${var.org}-${local.suffix}"
    kv        = "kv-${var.org}-${local.suffix}"
    vm        = "vm-jump-${local.suffix}"
    nic       = "nic-jump-${local.suffix}"
    pip       = "pip-jump-${local.suffix}"
    logger    = "logger-appinsights"
    diag      = "diag-apim-${local.suffix}"
    dns_link  = "link-apim-${local.suffix}"
    snet_apim = "snet-apim"
    snet_jump = "snet-jump"
  }

  tags = merge(var.tags, {
    env       = var.env
    workload  = "apim-demo"
    managedBy = "terraform"
  })

  # APIM default host names. Each gets its own FQDN-scoped private DNS zone with an apex (@) A record,
  # because Microsoft documents that a private zone for the apex azure-api.net is NOT supported.
  # https://learn.microsoft.com/azure/api-management/api-management-using-with-internal-vnet#dns-configuration-for-internal-virtual-network-scenarios
  apim_dns_zones = {
    gateway    = "${local.names.apim}.azure-api.net"
    portal     = "${local.names.apim}.portal.azure-api.net"
    developer  = "${local.names.apim}.developer.azure-api.net"
    management = "${local.names.apim}.management.azure-api.net"
    scm        = "${local.names.apim}.scm.azure-api.net"
  }

  apim_private_ip = try(tolist(module.apim.private_ip_addresses)[0], null)
}

# --------------------------------------------------------------------------
# 2. Monitoring: Log Analytics + workspace-based Application Insights
# --------------------------------------------------------------------------
module "log_analytics" {
  source  = "Azure/avm-res-operationalinsights-workspace/azurerm"
  version = "0.7.0"

  name             = local.names.law
  location         = var.location
  parent_id        = local.rg_id
  enable_telemetry = false
  tags             = local.tags

  log_analytics_workspace_sku               = "PerGB2018"
  log_analytics_workspace_retention_in_days = var.log_retention_days
  log_analytics_workspace_daily_quota_gb    = var.log_daily_cap_gb
}

module "app_insights" {
  source  = "Azure/avm-res-insights-component/azurerm"
  version = "0.5.0"

  name             = local.names.appi
  location         = var.location
  parent_id        = local.rg_id
  workspace_id     = module.log_analytics.resource_id
  enable_telemetry = false
  tags             = local.tags

  application_type     = "web"
  retention_in_days    = var.log_retention_days
  daily_data_cap_in_gb = var.log_daily_cap_gb
  sampling_percentage  = var.appinsights_sampling_percentage
}

# --------------------------------------------------------------------------
# 3. Network: NSGs, VNet, subnets
# --------------------------------------------------------------------------
# Classic-tier (stv2) internal-mode NSG rules.
# https://learn.microsoft.com/azure/api-management/api-management-using-with-internal-vnet#configure-nsg-rules
module "nsg_apim" {
  source  = "Azure/avm-res-network-networksecuritygroup/azurerm"
  version = "0.7.0"

  name             = local.names.nsg_apim
  location         = var.location
  parent_id        = local.rg_id
  enable_telemetry = false
  tags             = local.tags

  security_rules = {
    in_apim_management = {
      name                       = "Allow-In-ApiManagement-3443"
      description                = "Management endpoint for Azure portal and PowerShell"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "3443"
      source_address_prefix      = "ApiManagement"
      destination_address_prefix = "VirtualNetwork"
    }
    in_azure_lb = {
      name                       = "Allow-In-AzureLoadBalancer-6390"
      description                = "Azure infrastructure load balancer"
      priority                   = 110
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "6390"
      source_address_prefix      = "AzureLoadBalancer"
      destination_address_prefix = "VirtualNetwork"
    }
    in_jumpbox_https = {
      name                       = "Allow-In-JumpSubnet-443"
      description                = "Gateway and developer portal access from the jumpbox subnet"
      priority                   = 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefix      = var.jump_subnet_prefix
      destination_address_prefix = "VirtualNetwork"
    }
    out_storage = {
      name                       = "Allow-Out-Storage-443"
      description                = "Azure Storage dependency"
      priority                   = 100
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "Storage"
    }
    out_sql = {
      name                       = "Allow-Out-Sql-1433"
      description                = "Azure SQL dependency"
      priority                   = 110
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "1433"
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "Sql"
    }
    out_keyvault = {
      name                       = "Allow-Out-AzureKeyVault-443"
      description                = "Azure Key Vault dependency"
      priority                   = 120
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "AzureKeyVault"
    }
    out_monitor = {
      name                       = "Allow-Out-AzureMonitor-1886-443"
      description                = "Diagnostics, metrics, resource health and Application Insights"
      priority                   = 130
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_ranges    = ["1886", "443"]
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "AzureMonitor"
    }
    out_internet_80 = {
      name                       = "Allow-Out-Internet-80"
      description                = "Certificate validation and management"
      priority                   = 140
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "80"
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "Internet"
    }
  }
}

module "nsg_jump" {
  source  = "Azure/avm-res-network-networksecuritygroup/azurerm"
  version = "0.7.0"

  name             = local.names.nsg_jump
  location         = var.location
  parent_id        = local.rg_id
  enable_telemetry = false
  tags             = local.tags

  security_rules = {
    in_ssh_admin = {
      name                       = "Allow-In-SSH-AdminSource"
      description                = "SSH only from the admin source CIDR"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "22"
      source_address_prefix      = var.admin_source_cidr
      destination_address_prefix = "*"
    }
  }
}

module "vnet" {
  source  = "Azure/avm-res-network-virtualnetwork/azurerm"
  version = "0.23.0"

  name             = local.names.vnet
  location         = var.location
  parent_id        = local.rg_id
  address_space    = [var.vnet_address_space]
  enable_telemetry = false
  tags             = local.tags

  subnets = {
    apim = {
      name           = local.names.snet_apim
      address_prefix = var.apim_subnet_prefix
      # No delegation: APIM classic-tier injection requires "Delegate subnet to a service = None".
      network_security_group = { id = module.nsg_apim.resource_id }
      # UNVERIFIED: the AVM default is a "private subnet" (no default outbound access). APIM's documented
      # outbound dependencies are covered by the NSG above, but explicit outbound (NAT) is not documented
      # for classic injection, so keep default outbound access enabled for this subnet.
      default_outbound_access_enabled = true
    }
    jump = {
      name                            = local.names.snet_jump
      address_prefix                  = var.jump_subnet_prefix
      network_security_group          = { id = module.nsg_jump.resource_id }
      default_outbound_access_enabled = false # the jumpbox has its own public IP
    }
  }
}

# --------------------------------------------------------------------------
# 4. Identity for APIM (used for Key Vault access later)
# --------------------------------------------------------------------------
module "apim_identity" {
  source  = "Azure/avm-res-managedidentity-userassignedidentity/azurerm"
  version = "0.6.0"

  name                = local.names.id_apim
  location            = var.location
  resource_group_name = var.resource_group_name
  enable_telemetry    = false
  tags                = local.tags
}

# --------------------------------------------------------------------------
# 5. Key Vault (optional)
# No role assignment here: the pipeline identity has Contributor only. 'Key Vault Secrets User' for the APIM
# identity is granted by the admin step (infra/scripts/grant-rbac.ps1 -EnableKeyVaultAccess).
# Plain azurerm resource, deliberately NOT the AVM module: the AVM Key Vault module is azapi-based and has no
# purge-on-destroy / recover-on-create, so a teardown would leave a soft-deleted vault reserving the name.
# The plan (section 7) requires clean demo teardown, which the azurerm provider features block provides.
# --------------------------------------------------------------------------
resource "azurerm_key_vault" "this" {
  count = var.enable_key_vault ? 1 : 0

  name                = local.names.kv
  location            = var.location
  resource_group_name = var.resource_group_name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"
  tags                = local.tags

  rbac_authorization_enabled    = true
  purge_protection_enabled      = false # demo: clean teardown
  soft_delete_retention_days    = 7
  public_network_access_enabled = true # demo: no private endpoint, firewall off
}

# --------------------------------------------------------------------------
# 6. APIM Developer, internal VNet mode
# The AVM module supports virtual_network_type = "Internal" together with the subnet, so no azurerm fallback.
# Create/update/delete take 30-60+ minutes; azurerm_api_management default timeouts (3h) apply.
# --------------------------------------------------------------------------
module "apim" {
  source  = "Azure/avm-res-apimanagement-service/azurerm"
  version = "0.10.0"

  name                = local.names.apim
  location            = var.location
  resource_group_name = var.resource_group_name
  enable_telemetry    = false
  tags                = local.tags

  sku_name        = var.apim_sku_name
  publisher_name  = var.publisher_name
  publisher_email = var.publisher_email

  virtual_network_type      = "Internal"
  virtual_network_subnet_id = module.vnet.subnets["apim"].resource_id

  managed_identities = {
    system_assigned            = true
    user_assigned_resource_ids = [module.apim_identity.resource_id]
  }

  # GatewayLogs to resource-specific tables (log_analytics_destination_type = "Dedicated").
  diagnostic_settings = {
    law = {
      name                           = local.names.diag
      workspace_resource_id          = module.log_analytics.resource_id
      log_analytics_destination_type = "Dedicated"
      log_categories                 = ["GatewayLogs"]
      metric_categories              = []
    }
  }

  depends_on = [module.nsg_apim]
}

# --------------------------------------------------------------------------
# 7. Private DNS: one FQDN-scoped zone per APIM endpoint (not the apex azure-api.net zone)
# --------------------------------------------------------------------------
module "apim_dns" {
  source   = "Azure/avm-res-network-privatednszone/azurerm"
  version  = "0.6.0"
  for_each = local.apim_dns_zones

  domain_name      = each.value
  parent_id        = local.rg_id
  enable_telemetry = false
  tags             = local.tags

  a_records = {
    apex = {
      name         = "@"
      ttl          = 300
      ip_addresses = [local.apim_private_ip]
    }
  }

  virtual_network_links = {
    apim_vnet = {
      name               = local.names.dns_link
      virtual_network_id = module.vnet.resource_id
    }
  }
}

# --------------------------------------------------------------------------
# 8. APIM logger -> Application Insights (platform hook; APIOps attaches it to API diagnostics)
# --------------------------------------------------------------------------
resource "azurerm_api_management_logger" "appinsights" {
  name                = local.names.logger
  api_management_name = module.apim.name
  resource_group_name = var.resource_group_name
  resource_id         = module.app_insights.resource_id

  application_insights {
    instrumentation_key = module.app_insights.instrumentation_key
  }
}

# --------------------------------------------------------------------------
# 9. Jumpbox (toggle)
# --------------------------------------------------------------------------
module "jumpbox" {
  source  = "Azure/avm-res-compute-virtualmachine/azurerm"
  version = "0.22.1"
  count   = var.enable_jumpbox ? 1 : 0

  name                = local.names.vm
  location            = var.location
  resource_group_name = var.resource_group_name
  parent_id           = local.rg_id
  zone                = null
  enable_telemetry    = false
  tags                = local.tags

  os_type  = "Linux"
  sku_size = var.jumpbox_sku_size

  source_image_reference = {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  # SSH key authentication only.
  account_credentials = {
    admin_credentials = {
      username                           = var.jumpbox_admin_username
      ssh_keys                           = [var.admin_ssh_public_key]
      generate_admin_password_or_ssh_key = false
    }
    password_authentication_disabled = true
  }

  os_disk = {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  network_interfaces = {
    primary = {
      name = local.names.nic
      ip_configurations = {
        ipconfig1 = {
          name                          = "ipconfig1"
          private_ip_subnet_resource_id = module.vnet.subnets["jump"].resource_id
          create_public_ip_address      = true
          public_ip_address_name        = local.names.pip
        }
      }
    }
  }

  shutdown_schedules = {
    nightly = {
      daily_recurrence_time = var.jumpbox_shutdown_time
      timezone              = var.jumpbox_shutdown_timezone
      enabled               = true
    }
  }
}
