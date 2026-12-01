# Values for the APIOps configuration.<env>.yaml files.
output "resource_group_name" {
  value = module.platform.resource_group_name
}

output "apim_name" {
  value = module.platform.apim_name
}

output "apim_id" {
  value = module.platform.apim_id
}

output "apim_gateway_url" {
  value = module.platform.apim_gateway_url
}

output "apim_developer_portal_url" {
  value = module.platform.apim_developer_portal_url
}

output "apim_private_ip" {
  value = module.platform.apim_private_ip
}

output "apim_user_assigned_identity_principal_id" {
  value = module.platform.apim_user_assigned_identity_principal_id
}

output "apim_logger_name" {
  value = module.platform.apim_logger_name
}

output "log_analytics_workspace_id" {
  value = module.platform.log_analytics_workspace_id
}

output "app_insights_id" {
  value = module.platform.app_insights_id
}

output "key_vault_name" {
  value = module.platform.key_vault_name
}

output "key_vault_uri" {
  value = module.platform.key_vault_uri
}

output "private_dns_zones" {
  value = module.platform.private_dns_zones
}

output "jumpbox_name" {
  value = module.platform.jumpbox_name
}

output "jumpbox_public_ip" {
  sensitive = true # public repo: keep it out of workflow logs; read it with `terraform output`
  value     = module.platform.jumpbox_public_ip
}
