# Plan-time tests for the module. The provider is mocked, so no credentials, no features block,
# and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01"
  location          = "uksouth"
  tags              = { Environment = "tst" }

  namespaces = {
    "evhns-ldo-uks-tst-01" = {
      network_rulesets = {
        ip_rules = [{ ip_mask = "203.0.113.0/24" }]
      }

      hubs = {
        "evh-ldo-uks-tst-01" = {
          partition_count   = 4
          message_retention = 3

          consumer_groups = {
            "cgrp-ldo-uks-tst-01" = { user_metadata = "telemetry readers" }
          }
        }

        "evh-ldo-uks-tst-02" = {
          capture_description = {
            destination = {
              storage_account_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01/providers/Microsoft.Storage/storageAccounts/saldoukststcapture"
              blob_container_name = "capture"
            }
          }
        }
      }

      schema_groups = {
        "schemas-telemetry" = {}
      }
    }

    "evhns-ldo-uks-tst-02" = {
      sku                          = "Standard"
      auto_inflate_enabled         = true
      maximum_throughput_units     = 10
      local_authentication_enabled = true
      tags                         = { Team = "platform" }

      authorization_rules = {
        "rule-telemetry-sender" = { send = true }
      }

      hubs = {
        "evh-ldo-uks-tst-03" = {
          authorization_rules = {
            "rule-full-manage" = { listen = true, send = true, manage = true }
          }
        }
      }
    }
  }
}

# Defaults: Standard sku, one throughput unit, TLS 1.2, Entra ID only (local auth off), public
# network on (with the check surfacing rulesets), hubs with two partitions and one day retention.
run "sensible_defaults" {
  command = plan

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].sku == "Standard"
    error_message = "Namespaces should default to the Standard sku."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].capacity == 1
    error_message = "Namespaces should default to one throughput unit."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].local_authentication_enabled == false
    error_message = "Local (SAS) authentication should be off by default: Entra ID is the posture."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].minimum_tls_version == "1.2"
    error_message = "Minimum TLS should default to 1.2."
  }

  assert {
    condition     = azurerm_eventhub.this["evhns-ldo-uks-tst-01/evh-ldo-uks-tst-01"].partition_count == 4
    error_message = "Hub partition count should pass through."
  }

  assert {
    condition     = azurerm_eventhub.this["evhns-ldo-uks-tst-01/evh-ldo-uks-tst-02"].partition_count == 2
    error_message = "Hubs should default to two partitions."
  }

  assert {
    condition     = azurerm_eventhub.this["evhns-ldo-uks-tst-01/evh-ldo-uks-tst-02"].message_retention == 1
    error_message = "Hubs should default to one day retention."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].resource_group_name == "rg-ldo-uks-tst-01"
    error_message = "The resource group name should be parsed from resource_group_id."
  }
  # The file-level fixtures intentionally trip both informational checks (one namespace runs
  # SAS, one is public with no ruleset), which proves them.
  expect_failures = [check.local_auth_is_visible, check.open_namespaces_are_visible]
}

# Tags: module tags apply unless the namespace sets its own.
run "tags_fall_back_to_module_tags" {
  command = plan

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].tags["Environment"] == "tst"
    error_message = "Namespaces without their own tags should inherit the module tags."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-02"].tags["Team"] == "platform" && !contains(keys(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-02"].tags), "Environment")
    error_message = "Namespaces with their own tags should keep them, not merge the module tags."
  }
  # The file-level fixtures intentionally trip both informational checks (one namespace runs
  # SAS, one is public with no ruleset), which proves them.
  expect_failures = [check.local_auth_is_visible, check.open_namespaces_are_visible]
}

# Nested rendering: composite keys, capture destination, network rulesets as an attribute,
# identity, consumer group wiring, schema groups.
run "nested_resources_render" {
  command = plan

  assert {
    condition     = azurerm_eventhub_consumer_group.this["evhns-ldo-uks-tst-01/evh-ldo-uks-tst-01/cgrp-ldo-uks-tst-01"].user_metadata == "telemetry readers"
    error_message = "Consumer groups should flatten onto namespace/hub/group composite keys."
  }

  assert {
    condition     = tolist(azurerm_eventhub.this["evhns-ldo-uks-tst-01/evh-ldo-uks-tst-02"].capture_description)[0].destination[0].blob_container_name == "capture"
    error_message = "Capture destination should render."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].network_rulesets[0].default_action == "Deny"
    error_message = "Network rulesets should default to Deny when supplied."
  }

  assert {
    condition     = tolist(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].identity)[0].type == "SystemAssigned"
    error_message = "A namespace without identity should get a system-assigned identity."
  }

  assert {
    condition     = azurerm_eventhub_namespace_schema_group.this["evhns-ldo-uks-tst-01/schemas-telemetry"].schema_type == "Avro"
    error_message = "Schema groups should default to Avro with Forward compatibility."
  }

  assert {
    condition     = azurerm_eventhub_namespace_authorization_rule.this["evhns-ldo-uks-tst-02/rule-telemetry-sender"].send == true && azurerm_eventhub_namespace_authorization_rule.this["evhns-ldo-uks-tst-02/rule-telemetry-sender"].listen == false
    error_message = "Namespace authorization rules should carry only the rights asked for."
  }

  assert {
    condition     = azurerm_eventhub_authorization_rule.this["evhns-ldo-uks-tst-02/evh-ldo-uks-tst-03/rule-full-manage"].manage == true
    error_message = "Hub authorization rules should flatten onto namespace/hub/rule composite keys."
  }
  # The file-level fixtures intentionally trip both informational checks (one namespace runs
  # SAS, one is public with no ruleset), which proves them.
  expect_failures = [check.local_auth_is_visible, check.open_namespaces_are_visible]
}

# Validation: SAS rules on an Entra-only namespace are a contradiction.
run "auth_rules_without_local_auth_are_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        authorization_rules = {
          "rule-orphaned-sas" = { listen = true }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: manage requires listen and send.
run "manage_without_listen_send_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        local_authentication_enabled = true

        authorization_rules = {
          "rule-manage-only" = { manage = true }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: Basic sku cannot carry consumer groups, capture, or schema groups.
run "basic_sku_constraints_are_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        sku = "Basic"

        hubs = {
          "evh-ldo-uks-tst-04" = {
            consumer_groups = {
              "cgrp-not-allowed" = {}
            }
          }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: auto-inflate is Standard only.
run "premium_auto_inflate_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        sku                  = "Premium"
        auto_inflate_enabled = true
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: Premium capacity is a power-of-two processing unit count.
run "premium_capacity_is_validated" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        sku      = "Premium"
        capacity = 3
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: compaction needs Premium or a dedicated cluster.
run "retention_description_on_standard_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        hubs = {
          "evh-ldo-uks-tst-04" = {
            retention_description = {
              cleanup_policy = "Compact"
            }
          }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: customer managed keys need an identity on the namespace.
run "cmk_without_identity_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-03" = {
        identity = { type = "None" }
        customer_managed_key = {
          key_vault_key_ids = ["https://kv-ldo-uks-tst-01.vault.azure.net/keys/evhns-cmk/0000000000000000"]
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# azurerm 5 dropped TLS 1.0 and 1.1 on namespaces: a 4.x value fails the plan with the module's
# message instead of the provider's.
run "tls_below_1_2_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-04" = {
        minimum_tls_version = "1.0"
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Every namespace gets a system-assigned identity unless the caller says otherwise.
run "identity_defaults_to_system_assigned" {
  command = plan

  # The shared variables trip both informational checks (one namespace enables SAS, one is public
  # with no ruleset).
  expect_failures = [check.local_auth_is_visible, check.open_namespaces_are_visible]

  assert {
    condition     = one(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].identity).type == "SystemAssigned"
    error_message = "A namespace without identity should get a system-assigned identity."
  }
}

run "identity_none_omits_the_identity_block" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = {
        identity         = { type = "None" }
        network_rulesets = { ip_rules = [{ ip_mask = "203.0.113.0/24" }] }
      }
    }
  }

  assert {
    condition     = length(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].identity) == 0
    error_message = "identity = { type = \"None\" } should omit the identity block."
  }
}

run "user_assigned_identity_passes_through" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = {
        identity         = { type = "UserAssigned", identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-01"] }
        network_rulesets = { ip_rules = [{ ip_mask = "203.0.113.0/24" }] }
      }
    }
  }

  assert {
    condition     = one(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].identity).type == "UserAssigned" && length(one(azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].identity).identity_ids) == 1
    error_message = "A caller's UserAssigned identity should reach the namespace unchanged."
  }
}

run "rejects_deny_without_a_rule" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = { network_rulesets = {} }
    }
  }

  expect_failures = [var.namespaces]
}

run "shut_to_the_internet_altogether" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = {
        public_network_access_enabled = false
        network_rulesets              = { default_action = "Allow", public_network_access_enabled = false }
      }
    }
  }

  assert {
    condition     = !azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].public_network_access_enabled && azurerm_eventhub_namespace.this["evhns-ldo-uks-tst-01"].network_rulesets[0].trusted_service_access_enabled
    error_message = "The public side should be shut, with Microsoft's trusted services still let in."
  }
}

run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = { identity = { type = "Systemassigned" } }
    }
  }

  expect_failures = [var.namespaces]
}

run "rejects_user_assigned_identity_without_identity_ids" {
  command = plan

  variables {
    namespaces = {
      "evhns-ldo-uks-tst-01" = { identity = { type = "UserAssigned" } }
    }
  }

  expect_failures = [var.namespaces]
}
