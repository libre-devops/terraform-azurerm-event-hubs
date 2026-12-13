locals {
  location    = lookup(var.regions, var.loc, "uksouth")
  rg_name     = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  sa_name     = "sa${var.short}${var.loc}${terraform.workspace}cap002"
  evhns_main  = "evhns-${var.short}-${var.loc}-${terraform.workspace}-002"
  evhns_sas   = "evhns-${var.short}-${var.loc}-${terraform.workspace}-003"
  evh_streams = "evh-${var.short}-${var.loc}-${terraform.workspace}-001"
  evh_capture = "evh-${var.short}-${var.loc}-${terraform.workspace}-002"
  evh_legacy  = "evh-${var.short}-${var.loc}-${terraform.workspace}-003"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azurerm-event-hubs" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# Capture destination: hubs archive into this account. The container is a raw support resource
# (created management-plane via storage_account_id, so no data-plane firewall dance).
module "storage" {
  source  = "libre-devops/storage-account/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  storage_accounts = {
    (local.sa_name) = {}
  }
}

resource "azurerm_storage_container" "capture" {
  storage_account_id    = module.storage.ids[local.sa_name]
  name                  = "capture"
  container_access_type = "private"
}

# Complete call: the full surface across two namespaces. The first is the Entra-only posture
# (the default): auto-inflate, system identity, a locked-down network ruleset with trusted
# services allowed, consumer groups, capture, and a schema group. The second demonstrates the
# SAS path for clients that cannot do Entra ID: local auth flipped on (the module validates the
# contradiction otherwise) with namespace and hub scoped authorization rules; the
# local_auth_is_visible check deliberately surfaces it at plan time.
module "event_hubs" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  namespaces = {
    (local.evhns_main) = {
      sku                      = "Standard"
      capacity                 = 1
      auto_inflate_enabled     = true
      maximum_throughput_units = 10

      identity = {}

      network_rulesets = {
        default_action                 = "Deny"
        trusted_service_access_enabled = true

        ip_rules = [
          # TEST-NET-3 documentation range: stands in for an on-premises egress CIDR.
          { ip_mask = "203.0.113.0/24" }
        ]
      }

      hubs = {
        (local.evh_streams) = {
          partition_count   = 4
          message_retention = 3

          consumer_groups = {
            "cgrp-telemetry-processor" = { user_metadata = "Stream analytics ingestion path" }
            "cgrp-audit-archiver"      = { user_metadata = "Slow consumer batching to cold storage" }
          }
        }

        (local.evh_capture) = {
          partition_count = 2

          capture_description = {
            interval_in_seconds = 60

            destination = {
              storage_account_id  = module.storage.ids[local.sa_name]
              blob_container_name = azurerm_storage_container.capture.name
            }
          }
        }
      }

      schema_groups = {
        "schemas-telemetry" = {
          schema_compatibility = "Forward"
          schema_type          = "Avro"
        }
      }
    }

    (local.evhns_sas) = {
      local_authentication_enabled = true

      authorization_rules = {
        "rule-telemetry-sender" = { send = true }
      }

      hubs = {
        (local.evh_legacy) = {
          authorization_rules = {
            "rule-diagnostics-listener" = { listen = true }
          }
        }
      }
    }
  }
}
