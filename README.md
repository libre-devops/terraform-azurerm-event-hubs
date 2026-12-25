<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Event Hubs

Azure Event Hubs namespaces keyed by name, with hubs, consumer groups, authorization rules, and
schema groups nested per namespace, Entra ID first.

[![CI](https://github.com/libre-devops/terraform-azurerm-event-hubs/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-event-hubs/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-event-hubs?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-event-hubs/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-event-hubs)](./LICENSE)

---

## Overview

Event Hubs namespaces with their hubs, consumer groups, authorization rules at both scopes, schema
groups, capture, CMK and geo-DR pairing, in one map, with the SKU and authentication rules checked
at plan time:

- **Entra ID first**: `local_authentication_enabled` defaults to false, so SAS is off and
  clients use the Event Hubs data-plane roles. Authorization rules are SAS credentials, so
  defining any without flipping local auth on for that namespace fails the plan, not the apply;
  a `check` keeps SAS-enabled namespaces visible.
- **Sku rules at plan time**: Basic gets no extra consumer groups, no capture, no schema
  registry, and one day retention; auto-inflate is Standard only; Premium capacity is 1, 2, 4,
  8, or 16 processing units; compaction (`retention_description`) needs Premium or a dedicated
  cluster; `manage` rules must also `listen` and `send`.
- **Nested maps, composite keys**: hubs live under their namespace, consumer groups and rules
  under their hub, flattened onto `namespace/hub/child` keys for addressing and outputs.
- **Capture, schema registry, CMK, and geo-DR** are typed optionals: capture defaults to Avro
  every five minutes with the standard archive name format; schema groups default to
  Avro/Forward; customer managed keys validate that an identity exists to reach the vault.
- **System-assigned identity by default**: every namespace gets one unless `identity` is set;
  `identity = { type = "None" }` for none, or user-assigned identities with `identity_ids`. The
  `namespace_identities` output gives its principal id for role assignments.
- Secure defaults elsewhere: TLS 1.2 minimum, network rulesets defaulting to Deny with trusted
  services allowed when supplied, and an open-namespace `check` when public access has no
  ruleset.

The resource group is passed by id and parsed. All attributes are exported, including the
sensitive rule connection strings and `*_ids_zipmap` maps for composition.

## Usage

```hcl
module "event_hubs" {
  source  = "libre-devops/event-hubs/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  namespaces = {
    "evhns-ldo-uks-prd-001" = {
      auto_inflate_enabled     = true
      maximum_throughput_units = 10

      network_rulesets = {
        ip_rules = [{ ip_mask = "203.0.113.0/24" }]
      }

      hubs = {
        "evh-ldo-uks-prd-001" = {
          partition_count   = 4
          message_retention = 3

          consumer_groups = {
            "cgrp-telemetry-processor" = { user_metadata = "Stream analytics ingestion path" }
          }
        }
      }

      schema_groups = {
        "schemas-telemetry" = {}
      }
    }
  }
}
```

The `examples/minimal` stack is one namespace and one hub on pure defaults; `examples/complete`
exercises the full surface: auto-inflate, the default system-assigned identity, a Deny ruleset with trusted services,
consumer groups, capture into a real storage container, a schema group, and a second namespace
demonstrating the SAS path with namespace and hub scoped authorization rules.

## Upgrading from 5.0.x to 5.1.0

**System-assigned identity.** Every namespace now gets a system-assigned managed identity unless
`identity` is set. An existing namespace that had no identity gets an in-place update that adds one
on the next apply; nothing is replaced. To keep a namespace without one, set
`identity = { type = "None" }` on it:

```hcl
namespaces = {
  "evhns-ldo-uks-prd-001" = {
    identity = { type = "None" }
  }
}
```

`identity.type` is now required. `identity = {}`, which gave a system-assigned identity before,
fails the plan: remove the line (unset now means SystemAssigned) or write
`identity = { type = "SystemAssigned" }`. `identity_ids` is a list of strings, as in the other
Libre DevOps modules.

5.1.0 also checks at plan time what the provider or Azure refused at apply: `identity.type` must be
`None`, `SystemAssigned`, `UserAssigned` or `"SystemAssigned, UserAssigned"`, and `identity_ids` is
required for a `UserAssigned` type and not allowed for the others. A `customer_managed_key` still
needs an identity, so it cannot be combined with `identity = { type = "None" }`.

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`. azurerm 5 no longer accepts `1.0`
or `1.1` for a namespace's `minimum_tls_version`. The module's default was already `1.2`, so a call
that left it unset is unaffected; a namespace that set `1.0` or `1.1` now fails the plan with a
message saying to use `1.2`, rather than the provider's generic error. azurerm 5 also removed
`namespace_name` and `resource_group_name` from `azurerm_eventhub`; the module already passed
`namespace_id`, so every other input is unchanged.

From azurerm 5.3.0 the provider also refuses a network ruleset that denies by default with no
`ip_rules` or `virtual_network_rules`. On a namespace that exists it stops halfway through the apply, so
from 5.2.1 the module says so at plan: add a rule, set `default_action = "Allow"`, or leave
`network_rulesets` unset. To shut a namespace to the internet altogether, set
`public_network_access_enabled = false` on the namespace and in `network_rulesets`, with
`default_action = "Allow"`: private endpoints and trusted services still get through.

azurerm 5 also registers no resource providers by default. The subscription needs
`Microsoft.EventHub` registered; list it in the provider's `resource_providers_to_register`, as the
examples do.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `sas_keys_off` | `azurerm_eventhub_namespace` | Set `local_authentication_enabled` to false, so that SAS keys stop working and clients sign in with Microsoft Entra ID. Ignore this while a client can only use a key. |
| `network_rules_enforced` | `azurerm_eventhub_namespace` | Set `default_action` to Deny in `network_rulesets`, because Azure ignores `ip_rule` and `virtual_network_rule` and lets every network in while it is Allow. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

<!-- BEGIN_TF_DOCS -->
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

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_eventhub.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub) | resource |
| [azurerm_eventhub_authorization_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_authorization_rule) | resource |
| [azurerm_eventhub_consumer_group.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_consumer_group) | resource |
| [azurerm_eventhub_namespace.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_namespace) | resource |
| [azurerm_eventhub_namespace_authorization_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_namespace_authorization_rule) | resource |
| [azurerm_eventhub_namespace_customer_managed_key.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_namespace_customer_managed_key) | resource |
| [azurerm_eventhub_namespace_disaster_recovery_config.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_namespace_disaster_recovery_config) | resource |
| [azurerm_eventhub_namespace_schema_group.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/eventhub_namespace_schema_group) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the namespaces. | `string` | n/a | yes |
| <a name="input_namespaces"></a> [namespaces](#input\_namespaces) | Event Hubs namespaces keyed by name, each carrying its hubs, consumer groups, authorization<br/>rules, and schema groups as nested maps keyed by name.<br/><br/>AUTH POSTURE: local\_authentication\_enabled defaults to FALSE, so SAS is off and clients<br/>authenticate with Entra ID (grant senders/receivers the Azure Event Hubs Data Sender or<br/>Data Receiver role). Authorization rules (SAS) at either level require flipping it to true,<br/>validated at plan time so the contradiction cannot deploy.<br/><br/>SKU RULES (validated): Basic allows no extra consumer groups (only $Default), no capture, no<br/>schema groups, and one day retention. auto\_inflate is Standard only. Premium capacity is<br/>1, 2, 4, 8, or 16 processing units. retention\_description (compaction) needs Premium or a<br/>dedicated cluster.<br/><br/>IDENTITY: each namespace gets a system-assigned identity unless identity is set.<br/>identity = { type = "None" } leaves a namespace with no identity; UserAssigned or<br/>"SystemAssigned, UserAssigned" take identity\_ids. | <pre>map(object({<br/>    sku      = optional(string, "Standard")<br/>    capacity = optional(number, 1)<br/>    tags     = optional(map(string))<br/><br/>    auto_inflate_enabled     = optional(bool, false)<br/>    maximum_throughput_units = optional(number)<br/>    dedicated_cluster_id     = optional(string)<br/><br/>    local_authentication_enabled  = optional(bool, false)<br/>    minimum_tls_version           = optional(string, "1.2")<br/>    public_network_access_enabled = optional(bool, true)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    network_rulesets = optional(object({<br/>      default_action                 = optional(string, "Deny")<br/>      public_network_access_enabled  = optional(bool, true)<br/>      trusted_service_access_enabled = optional(bool, true)<br/>      ip_rules = optional(list(object({<br/>        ip_mask = string<br/>        action  = optional(string, "Allow")<br/>      })), [])<br/>      virtual_network_rules = optional(list(object({<br/>        subnet_id                                       = string<br/>        ignore_missing_virtual_network_service_endpoint = optional(bool, false)<br/>      })), [])<br/>    }))<br/><br/>    authorization_rules = optional(map(object({<br/>      listen = optional(bool, false)<br/>      send   = optional(bool, false)<br/>      manage = optional(bool, false)<br/>    })), {})<br/><br/>    hubs = optional(map(object({<br/>      partition_count   = optional(number, 2)<br/>      message_retention = optional(number, 1)<br/>      status            = optional(string, "Active")<br/><br/>      capture_description = optional(object({<br/>        enabled             = optional(bool, true)<br/>        encoding            = optional(string, "Avro")<br/>        interval_in_seconds = optional(number, 300)<br/>        size_limit_in_bytes = optional(number, 314572800)<br/>        skip_empty_archives = optional(bool, true)<br/><br/>        destination = object({<br/>          name                = optional(string, "EventHubArchive.AzureBlockBlob")<br/>          storage_account_id  = string<br/>          blob_container_name = string<br/>          archive_name_format = optional(string, "{Namespace}/{EventHub}/{PartitionId}/{Year}/{Month}/{Day}/{Hour}/{Minute}/{Second}")<br/>        })<br/>      }))<br/><br/>      retention_description = optional(object({<br/>        cleanup_policy                    = string<br/>        retention_time_in_hours           = optional(number)<br/>        tombstone_retention_time_in_hours = optional(number)<br/>      }))<br/><br/>      consumer_groups = optional(map(object({<br/>        user_metadata = optional(string)<br/>      })), {})<br/><br/>      authorization_rules = optional(map(object({<br/>        listen = optional(bool, false)<br/>        send   = optional(bool, false)<br/>        manage = optional(bool, false)<br/>      })), {})<br/>    })), {})<br/><br/>    schema_groups = optional(map(object({<br/>      schema_compatibility = optional(string, "Forward")<br/>      schema_type          = optional(string, "Avro")<br/>    })), {})<br/><br/>    customer_managed_key = optional(object({<br/>      key_vault_key_ids                 = list(string)<br/>      user_assigned_identity_id         = optional(string)<br/>      infrastructure_encryption_enabled = optional(bool)<br/>    }))<br/><br/>    disaster_recovery_config = optional(object({<br/>      name                 = string<br/>      partner_namespace_id = string<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group the namespaces are created in. The resource group name and subscription are parsed from this id. | `string` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to the namespaces (unless a namespace sets its own). | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_consumer_group_ids"></a> [consumer\_group\_ids](#output\_consumer\_group\_ids) | Map of namespace/hub/group composite key to consumer group id. |
| <a name="output_hub_authorization_rule_ids"></a> [hub\_authorization\_rule\_ids](#output\_hub\_authorization\_rule\_ids) | Map of namespace/hub/rule composite key to hub authorization rule id. |
| <a name="output_hub_authorization_rule_primary_connection_strings"></a> [hub\_authorization\_rule\_primary\_connection\_strings](#output\_hub\_authorization\_rule\_primary\_connection\_strings) | Map of namespace/hub/rule composite key to the rule's primary connection string. |
| <a name="output_hub_ids"></a> [hub\_ids](#output\_hub\_ids) | Map of namespace/hub composite key to event hub id. |
| <a name="output_hub_ids_zipmap"></a> [hub\_ids\_zipmap](#output\_hub\_ids\_zipmap) | Map of namespace/hub composite key to a { name, id } object, for passing where both are needed together. |
| <a name="output_hub_partition_ids"></a> [hub\_partition\_ids](#output\_hub\_partition\_ids) | Map of namespace/hub composite key to the hub's partition ids. |
| <a name="output_namespace_authorization_rule_ids"></a> [namespace\_authorization\_rule\_ids](#output\_namespace\_authorization\_rule\_ids) | Map of namespace/rule composite key to namespace authorization rule id. |
| <a name="output_namespace_authorization_rule_primary_connection_strings"></a> [namespace\_authorization\_rule\_primary\_connection\_strings](#output\_namespace\_authorization\_rule\_primary\_connection\_strings) | Map of namespace/rule composite key to the rule's primary connection string. |
| <a name="output_namespace_disaster_recovery_config_ids"></a> [namespace\_disaster\_recovery\_config\_ids](#output\_namespace\_disaster\_recovery\_config\_ids) | Map of namespace name to its disaster recovery config id, when one is set. |
| <a name="output_namespace_identities"></a> [namespace\_identities](#output\_namespace\_identities) | Map of namespace name to its identity { principal\_id, tenant\_id }: the system-assigned identity every namespace has by default, for role assignments (null where identity is None). |
| <a name="output_namespace_ids"></a> [namespace\_ids](#output\_namespace\_ids) | Map of namespace name to its resource id. |
| <a name="output_namespace_ids_zipmap"></a> [namespace\_ids\_zipmap](#output\_namespace\_ids\_zipmap) | Map of namespace name to a { name, id } object, for passing where both are needed together. |
| <a name="output_namespace_names"></a> [namespace\_names](#output\_namespace\_names) | The namespace names. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | Resource group name parsed from resource\_group\_id. |
| <a name="output_schema_group_ids"></a> [schema\_group\_ids](#output\_schema\_group\_ids) | Map of namespace/group composite key to schema group id. |
| <a name="output_subscription_id"></a> [subscription\_id](#output\_subscription\_id) | Subscription id parsed from resource\_group\_id. |
| <a name="output_tags"></a> [tags](#output\_tags) | The base tags applied to the namespaces. |
<!-- END_TF_DOCS -->
