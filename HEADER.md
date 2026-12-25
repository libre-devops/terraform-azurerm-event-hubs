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
