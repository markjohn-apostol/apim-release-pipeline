output "resource_group_name" {
  description = "Resource group (APIOps configuration: resourceGroupName)."
  value       = var.resource_group_name
}

output "apim_name" {
  description = "APIM instance name (APIOps configuration: apimServiceName)."
  value       = module.apim.name
}

output "apim_id" {
  description = "APIM resource ID."
  value       = module.apim.resource_id
}

output "apim_gateway_url" {
  description = "Gateway URL. Internal mode: resolvable only inside the VNet (use the jumpbox)."
  value       = "https://${local.names.apim}.azure-api.net"
}

output "apim_developer_portal_url" {
  description = "Developer portal URL (internal)."
  value       = "https://${local.names.apim}.developer.azure-api.net"
}

output "apim_private_ip" {
  description = "APIM private virtual IP."
  value       = local.apim_private_ip
}

output "apim_user_assigned_identity_id" {
  description = "Resource ID of the APIM user-assigned identity."
  value       = module.apim_identity.resource_id
}

output "apim_user_assigned_identity_principal_id" {
  description = "Principal ID of the APIM user-assigned identity."
  value       = module.apim_identity.principal_id
}

output "apim_logger_name" {
  description = "APIM logger name (APIOps configuration: logger)."
  value       = azurerm_api_management_logger.appinsights.name
}

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace resource ID."
  value       = module.log_analytics.resource_id
}

output "app_insights_id" {
  description = "Application Insights resource ID."
  value       = module.app_insights.resource_id
}

output "key_vault_name" {
  description = "Key Vault name, or null when enable_key_vault = false."
  value       = try(azurerm_key_vault.this[0].name, null)
}

output "key_vault_uri" {
  description = "Key Vault URI, or null when enable_key_vault = false."
  value       = try(azurerm_key_vault.this[0].vault_uri, null)
}

output "private_dns_zones" {
  description = "Private DNS zone names created for the APIM endpoints."
  value       = values(local.apim_dns_zones)
}

output "jumpbox_name" {
  description = "Jumpbox VM name, or null when disabled."
  value       = var.enable_jumpbox ? local.names.vm : null
}

output "jumpbox_public_ip" {
  description = "Jumpbox public IP address, or null when disabled."
  value       = try(one(values(module.jumpbox[0].public_ips)).ip_address, null)
}
