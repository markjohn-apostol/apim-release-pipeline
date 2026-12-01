module "platform" {
  source = "../../modules/platform"

  env                 = var.env
  location            = var.location
  org                 = var.org
  resource_group_name = var.resource_group_name
  tags                = var.tags

  vnet_address_space = var.vnet_address_space
  apim_subnet_prefix = var.apim_subnet_prefix
  jump_subnet_prefix = var.jump_subnet_prefix

  publisher_name  = var.publisher_name
  publisher_email = var.publisher_email

  enable_key_vault     = var.enable_key_vault
  enable_jumpbox       = var.enable_jumpbox
  admin_source_cidr    = var.admin_source_cidr
  admin_ssh_public_key = var.admin_ssh_public_key
}
