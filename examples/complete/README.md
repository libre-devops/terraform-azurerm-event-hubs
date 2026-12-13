<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the full surface across two namespaces. The first is the Entra-only posture (the
default): auto-inflate, system identity, a locked-down network ruleset with trusted services
allowed, consumer groups, capture archiving into a real storage container, and a schema group.
The second demonstrates the SAS path for clients that cannot do Entra ID: local auth flipped on
(the module validates the contradiction otherwise) with namespace and hub scoped authorization
rules, which the local_auth_is_visible check deliberately surfaces at plan time. The environment
comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_event_hubs"></a> [event\_hubs](#module\_event\_hubs) | ../../ | n/a |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_storage"></a> [storage](#module\_storage) | libre-devops/storage-account/azurerm | ~> 5.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_storage_container.capture](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

No outputs.
<!-- END_TF_DOCS -->
