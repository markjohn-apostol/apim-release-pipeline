# Non-secret values only. publisher_email, admin_source_cidr and admin_ssh_public_key are NOT set here:
# the pipeline injects them (TF_VAR_*), and locally you put them in a git-ignored *.auto.tfvars / local.tfvars file.
env                 = "dev"
location            = "eastus"
org                 = "mapostol"
resource_group_name = "rg-apim-dev-eus"

vnet_address_space = "10.10.0.0/16"
apim_subnet_prefix = "10.10.1.0/24"
jump_subnet_prefix = "10.10.2.0/24"

enable_key_vault = false
enable_jumpbox   = true

tags = {
  costCenter = "TODO-set-cost-center"
  # owner  = "TODO"   # optional
  # expiry = "TODO"   # optional, demo housekeeping (yyyy-mm-dd)
}
