# Event Hubs namespaces keyed by name, with hubs, consumer groups, authorization rules, and
# schema groups nested per namespace. Nested resources flatten into composite keys
# ("namespace/hub", "namespace/hub/group") so everything stays plan-known and addressable.
# The resource group is passed by id and parsed.
locals {
  rg      = provider::azurerm::parse_resource_id(var.resource_group_id)
  rg_name = local.rg.resource_group_name

  # System-assigned unless the caller says otherwise: identity = { type = "None" } opts out.
  identities = {
    for k, n in var.namespaces : k => (
      n.identity == null ? { type = "SystemAssigned", identity_ids = tolist(null) } :
      n.identity.type == "None" ? null : n.identity
    )
  }

  hubs = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for hub_name, hub in ns.hubs : {
          key      = "${ns_name}/${hub_name}"
          ns_name  = ns_name
          hub_name = hub_name
          hub      = hub
        }
      ]
    ]) : pair.key => pair
  }

  consumer_groups = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for hub_name, hub in ns.hubs : [
          for cg_name, cg in hub.consumer_groups : {
            key      = "${ns_name}/${hub_name}/${cg_name}"
            ns_name  = ns_name
            hub_name = hub_name
            cg_name  = cg_name
            cg       = cg
          }
        ]
      ]
    ]) : pair.key => pair
  }

  hub_authorization_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for hub_name, hub in ns.hubs : [
          for rule_name, rule in hub.authorization_rules : {
            key       = "${ns_name}/${hub_name}/${rule_name}"
            ns_name   = ns_name
            hub_name  = hub_name
            rule_name = rule_name
            rule      = rule
          }
        ]
      ]
    ]) : pair.key => pair
  }

  namespace_authorization_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for rule_name, rule in ns.authorization_rules : {
          key       = "${ns_name}/${rule_name}"
          ns_name   = ns_name
          rule_name = rule_name
          rule      = rule
        }
      ]
    ]) : pair.key => pair
  }

  schema_groups = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for sg_name, sg in ns.schema_groups : {
          key     = "${ns_name}/${sg_name}"
          ns_name = ns_name
          sg_name = sg_name
          sg      = sg
        }
      ]
    ]) : pair.key => pair
  }
}

resource "azurerm_eventhub_namespace" "this" {
  for_each = var.namespaces

  resource_group_name = local.rg_name
  location            = var.location
  tags                = each.value.tags != null ? each.value.tags : var.tags

  name     = each.key
  sku      = each.value.sku
  capacity = each.value.capacity

  auto_inflate_enabled     = each.value.auto_inflate_enabled
  maximum_throughput_units = each.value.maximum_throughput_units
  dedicated_cluster_id     = each.value.dedicated_cluster_id

  local_authentication_enabled  = each.value.local_authentication_enabled
  minimum_tls_version           = each.value.minimum_tls_version
  public_network_access_enabled = each.value.public_network_access_enabled

  dynamic "identity" {
    for_each = local.identities[each.key] == null ? [] : [local.identities[each.key]]

    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  network_rulesets = each.value.network_rulesets != null ? [{
    default_action                 = each.value.network_rulesets.default_action
    public_network_access_enabled  = each.value.network_rulesets.public_network_access_enabled
    trusted_service_access_enabled = each.value.network_rulesets.trusted_service_access_enabled
    ip_rule = [
      for r in each.value.network_rulesets.ip_rules : {
        ip_mask = r.ip_mask
        action  = r.action
      }
    ]
    virtual_network_rule = [
      for r in each.value.network_rulesets.virtual_network_rules : {
        subnet_id                                       = r.subnet_id
        ignore_missing_virtual_network_service_endpoint = r.ignore_missing_virtual_network_service_endpoint
      }
    ]
  }] : null
}

resource "azurerm_eventhub" "this" {
  for_each = local.hubs

  namespace_id = azurerm_eventhub_namespace.this[each.value.ns_name].id

  name              = each.value.hub_name
  partition_count   = each.value.hub.partition_count
  message_retention = each.value.hub.message_retention
  status            = each.value.hub.status

  dynamic "capture_description" {
    for_each = each.value.hub.capture_description != null ? [each.value.hub.capture_description] : []

    content {
      enabled             = capture_description.value.enabled
      encoding            = capture_description.value.encoding
      interval_in_seconds = capture_description.value.interval_in_seconds
      size_limit_in_bytes = capture_description.value.size_limit_in_bytes
      skip_empty_archives = capture_description.value.skip_empty_archives

      destination {
        name                = capture_description.value.destination.name
        storage_account_id  = capture_description.value.destination.storage_account_id
        blob_container_name = capture_description.value.destination.blob_container_name
        archive_name_format = capture_description.value.destination.archive_name_format
      }
    }
  }

  dynamic "retention_description" {
    for_each = each.value.hub.retention_description != null ? [each.value.hub.retention_description] : []

    content {
      cleanup_policy                    = retention_description.value.cleanup_policy
      retention_time_in_hours           = retention_description.value.retention_time_in_hours
      tombstone_retention_time_in_hours = retention_description.value.tombstone_retention_time_in_hours
    }
  }
}

resource "azurerm_eventhub_consumer_group" "this" {
  for_each = local.consumer_groups

  resource_group_name = local.rg_name
  namespace_name      = azurerm_eventhub_namespace.this[each.value.ns_name].name
  eventhub_name       = azurerm_eventhub.this["${each.value.ns_name}/${each.value.hub_name}"].name

  name          = each.value.cg_name
  user_metadata = each.value.cg.user_metadata
}

resource "azurerm_eventhub_namespace_authorization_rule" "this" {
  for_each = local.namespace_authorization_rules

  resource_group_name = local.rg_name
  namespace_name      = azurerm_eventhub_namespace.this[each.value.ns_name].name

  name   = each.value.rule_name
  listen = each.value.rule.listen
  send   = each.value.rule.send
  manage = each.value.rule.manage
}

resource "azurerm_eventhub_authorization_rule" "this" {
  for_each = local.hub_authorization_rules

  resource_group_name = local.rg_name
  namespace_name      = azurerm_eventhub_namespace.this[each.value.ns_name].name
  eventhub_name       = azurerm_eventhub.this["${each.value.ns_name}/${each.value.hub_name}"].name

  name   = each.value.rule_name
  listen = each.value.rule.listen
  send   = each.value.rule.send
  manage = each.value.rule.manage
}

resource "azurerm_eventhub_namespace_schema_group" "this" {
  for_each = local.schema_groups

  namespace_id = azurerm_eventhub_namespace.this[each.value.ns_name].id

  name                 = each.value.sg_name
  schema_compatibility = each.value.sg.schema_compatibility
  schema_type          = each.value.sg.schema_type
}

resource "azurerm_eventhub_namespace_customer_managed_key" "this" {
  for_each = { for k, v in var.namespaces : k => v.customer_managed_key if v.customer_managed_key != null }

  eventhub_namespace_id = azurerm_eventhub_namespace.this[each.key].id

  key_vault_key_ids                 = each.value.key_vault_key_ids
  user_assigned_identity_id         = each.value.user_assigned_identity_id
  infrastructure_encryption_enabled = each.value.infrastructure_encryption_enabled
}

resource "azurerm_eventhub_namespace_disaster_recovery_config" "this" {
  for_each = { for k, v in var.namespaces : k => v.disaster_recovery_config if v.disaster_recovery_config != null }

  resource_group_name = local.rg_name
  namespace_name      = azurerm_eventhub_namespace.this[each.key].name

  name                 = each.value.name
  partner_namespace_id = each.value.partner_namespace_id
}
