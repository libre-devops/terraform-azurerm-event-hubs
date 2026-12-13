locals {
  location   = lookup(var.regions, var.loc, "uksouth")
  rg_name    = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  evhns_name = "evhns-${var.short}-${var.loc}-${terraform.workspace}-001"
  evh_name   = "evh-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# Minimal call: one Standard namespace with one hub on pure defaults (Entra ID only, TLS 1.2,
# two partitions, one day retention). The open-namespace check will point out the missing
# network ruleset; the complete example shows the full posture.
module "event_hubs" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  namespaces = {
    (local.evhns_name) = {
      hubs = {
        (local.evh_name) = {}
      }
    }
  }
}
