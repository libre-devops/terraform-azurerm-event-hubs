# Post-plan sanity checks: informational (warn), they never fail an apply.

check "has_namespaces" {
  assert {
    condition     = length(var.namespaces) > 0
    error_message = "No namespaces are defined: the module call creates nothing."
  }
}

# SAS credentials are the legacy posture; Entra ID data-plane roles are the default here. Legal,
# sometimes necessary (legacy SDKs, Kafka clients on SASL/PLAIN), always worth seeing.
check "local_auth_is_visible" {
  assert {
    condition     = alltrue([for n in values(var.namespaces) : !n.local_authentication_enabled])
    error_message = "At least one namespace enables local (SAS) authentication: prefer Entra ID data-plane roles where the clients allow it."
  }
}

# A namespace reachable from everywhere with no network ruleset is the widest posture. Legal,
# common in dev, worth seeing at plan time.
check "open_namespaces_are_visible" {
  assert {
    condition = alltrue([
      for n in values(var.namespaces) :
      !n.public_network_access_enabled || n.network_rulesets != null
    ])
    error_message = "At least one namespace has public network access with no network ruleset: consider ip_rules, virtual_network_rules, or a private endpoint."
  }
}
