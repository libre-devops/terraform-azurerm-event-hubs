policytest {
  targets = ["event_hubs.policy.hcl"]
}

# What the module builds when only the required inputs are given. It leaves network_rulesets out.
resource "azurerm_eventhub_namespace" "module_defaults" {
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets              = null
  }
}

# What Azure fills in when network_rulesets is left out. There are no rules to enforce.
resource "azurerm_eventhub_namespace" "allow_without_rules" {
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets              = [{ default_action = "Allow", ip_rule = [], virtual_network_rule = [] }]
  }
}

resource "azurerm_eventhub_namespace" "listed_addresses_only" {
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets = [{
      default_action       = "Deny"
      ip_rule              = [{ ip_mask = "203.0.113.0/24", action = "Allow" }]
      virtual_network_rule = null
    }]
  }
}

resource "azurerm_eventhub_namespace" "listed_subnets_only" {
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets = [{
      default_action       = "Deny"
      ip_rule              = null
      virtual_network_rule = [{ subnet_id = "example" }]
    }]
  }
}

# With public access off, only private endpoints work and the ruleset does not matter.
resource "azurerm_eventhub_namespace" "public_access_off" {
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = false
    network_rulesets = [{
      default_action       = "Allow"
      ip_rule              = [{ ip_mask = "203.0.113.0/24", action = "Allow" }]
      virtual_network_rule = []
    }]
  }
}

resource "azurerm_eventhub_namespace" "sas_keys_on" {
  expect_failure = true
  attrs = {
    local_authentication_enabled  = true
    public_network_access_enabled = true
    network_rulesets              = null
  }
}

resource "azurerm_eventhub_namespace" "ip_rules_not_enforced" {
  expect_failure = true
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets = [{
      default_action       = "Allow"
      ip_rule              = [{ ip_mask = "203.0.113.0/24", action = "Allow" }]
      virtual_network_rule = []
    }]
  }
}

resource "azurerm_eventhub_namespace" "subnet_rules_not_enforced" {
  expect_failure = true
  attrs = {
    local_authentication_enabled  = false
    public_network_access_enabled = true
    network_rulesets = [{
      default_action       = "Allow"
      ip_rule              = []
      virtual_network_rule = [{ subnet_id = "example" }]
    }]
  }
}
