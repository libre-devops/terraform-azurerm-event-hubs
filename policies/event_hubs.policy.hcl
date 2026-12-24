# The secure defaults of this module's Event Hubs namespaces. In an HCP Terraform or Terraform Enterprise policy set
# they check every azurerm_eventhub_namespace in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_eventhub_namespace" "sas_keys_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.local_authentication_enabled == false
    error_message = "Set local_authentication_enabled to false, so that SAS keys stop working and clients sign in with Microsoft Entra ID. Ignore this while a client can only use a key."
  }
}

resource_policy "azurerm_eventhub_namespace" "network_rules_enforced" {
  enforcement_level = "advisory"

  locals {
    public_access_off = attrs.public_network_access_enabled == false
    # Azure fills these in when they are left out, so a plan may not know them yet.
    rulesets = attrs.network_rulesets != null ? attrs.network_rulesets : []

    # Rulesets that list somebody.
    actions_with_rules = [
      for ruleset in local.rulesets : ruleset.default_action
      if(ruleset.ip_rule != null ? core::length(ruleset.ip_rule) > 0 : false) || (ruleset.virtual_network_rule != null ? core::length(ruleset.virtual_network_rule) > 0 : false)
    ]
  }

  enforce {
    condition     = core::anytrue([local.public_access_off, core::alltrue([for action in local.actions_with_rules : action == "Deny"])])
    error_message = "Set default_action to Deny in network_rulesets, because Azure ignores ip_rule and virtual_network_rule and lets every network in while it is Allow."
  }
}
