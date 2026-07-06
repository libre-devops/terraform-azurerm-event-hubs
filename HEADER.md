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

Event Hubs is the estate's streaming front door, and its quirks are all sku and auth shaped. The
module folds the family (namespace, hubs, consumer groups, authorization rules at both scopes,
schema groups, capture, CMK, geo-DR pairing) into one map with the quirks validated:

- **Entra ID first**: `local_authentication_enabled` defaults to false, so SAS is off and
  clients use the Event Hubs data-plane roles. Authorization rules are SAS credentials, so
  defining any without flipping local auth on for that namespace fails the plan, not the apply;
  a `check` keeps SAS-enabled namespaces visible.
- **Sku rules at plan time**: Basic gets no extra consumer groups, no capture, no schema
  registry, and one day retention; auto-inflate is Standard only; Premium capacity is 1, 2, 4,
  8, or 16 processing units; compaction (`retention_description`) needs Premium or a dedicated
  cluster; `manage` rules must also `listen` and `send`. All validated before Azure gets a say.
- **Nested maps, composite keys**: hubs live under their namespace, consumer groups and rules
  under their hub, flattened onto `namespace/hub/child` keys for addressing and outputs.
- **Capture, schema registry, CMK, and geo-DR** are typed optionals: capture defaults to Avro
  every five minutes with the standard archive name format; schema groups default to
  Avro/Forward; customer managed keys validate that an identity exists to reach the vault.
- Secure defaults elsewhere: TLS 1.2 minimum, network rulesets defaulting to Deny with trusted
  services allowed when supplied, and an open-namespace `check` when public access has no
  ruleset.

The resource group is passed by id and parsed. All attributes are exported, including the
sensitive rule connection strings and `*_ids_zipmap` maps for composition.

## Usage

```hcl
module "event_hubs" {
  source  = "libre-devops/event-hubs/azurerm"
  version = "~> 4.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  namespaces = {
    "evhns-ldo-uks-prd-001" = {
      auto_inflate_enabled     = true
      maximum_throughput_units = 10

      identity = {}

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
exercises the full surface: auto-inflate, identity, a Deny ruleset with trusted services,
consumer groups, capture into a real storage container, a schema group, and a second namespace
demonstrating the SAS path with namespace and hub scoped authorization rules.
