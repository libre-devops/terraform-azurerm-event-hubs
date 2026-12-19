output "consumer_group_ids" {
  description = "Map of namespace/hub/group composite key to consumer group id."
  value       = { for k, v in azurerm_eventhub_consumer_group.this : k => v.id }
}

output "hub_authorization_rule_ids" {
  description = "Map of namespace/hub/rule composite key to hub authorization rule id."
  value       = { for k, v in azurerm_eventhub_authorization_rule.this : k => v.id }
}

output "hub_authorization_rule_primary_connection_strings" {
  description = "Map of namespace/hub/rule composite key to the rule's primary connection string."
  value       = { for k, v in azurerm_eventhub_authorization_rule.this : k => v.primary_connection_string }
  sensitive   = true
}

output "hub_ids" {
  description = "Map of namespace/hub composite key to event hub id."
  value       = { for k, v in azurerm_eventhub.this : k => v.id }
}

output "hub_ids_zipmap" {
  description = "Map of namespace/hub composite key to a { name, id } object, for passing where both are needed together."
  value       = { for k, v in azurerm_eventhub.this : k => { name = v.name, id = v.id } }
}

output "hub_partition_ids" {
  description = "Map of namespace/hub composite key to the hub's partition ids."
  value       = { for k, v in azurerm_eventhub.this : k => v.partition_ids }
}

output "namespace_authorization_rule_ids" {
  description = "Map of namespace/rule composite key to namespace authorization rule id."
  value       = { for k, v in azurerm_eventhub_namespace_authorization_rule.this : k => v.id }
}

output "namespace_authorization_rule_primary_connection_strings" {
  description = "Map of namespace/rule composite key to the rule's primary connection string."
  value       = { for k, v in azurerm_eventhub_namespace_authorization_rule.this : k => v.primary_connection_string }
  sensitive   = true
}

output "namespace_disaster_recovery_config_ids" {
  description = "Map of namespace name to its disaster recovery config id, when one is set."
  value       = { for k, v in azurerm_eventhub_namespace_disaster_recovery_config.this : k => v.id }
}

output "namespace_identities" {
  description = "Map of namespace name to its identity { principal_id, tenant_id }: the system-assigned identity every namespace has by default, for role assignments (null where identity is None)."
  value = {
    for k, v in azurerm_eventhub_namespace.this : k => try({
      principal_id = v.identity[0].principal_id
      tenant_id    = v.identity[0].tenant_id
    }, null)
  }
}

output "namespace_ids" {
  description = "Map of namespace name to its resource id."
  value       = { for k, v in azurerm_eventhub_namespace.this : k => v.id }
}

output "namespace_ids_zipmap" {
  description = "Map of namespace name to a { name, id } object, for passing where both are needed together."
  value       = { for k, v in azurerm_eventhub_namespace.this : k => { name = v.name, id = v.id } }
}

output "namespace_names" {
  description = "The namespace names."
  value       = keys(azurerm_eventhub_namespace.this)
}

output "resource_group_name" {
  description = "Resource group name parsed from resource_group_id."
  value       = local.rg_name
}

output "schema_group_ids" {
  description = "Map of namespace/group composite key to schema group id."
  value       = { for k, v in azurerm_eventhub_namespace_schema_group.this : k => v.id }
}

output "subscription_id" {
  description = "Subscription id parsed from resource_group_id."
  value       = local.rg.subscription_id
}

output "tags" {
  description = "The base tags applied to the namespaces."
  value       = var.tags
}
