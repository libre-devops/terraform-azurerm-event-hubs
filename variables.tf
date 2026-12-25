variable "location" {
  description = "Azure region for the namespaces."
  type        = string
}

variable "namespaces" {
  description = <<-EOT
    Event Hubs namespaces keyed by name, each carrying its hubs, consumer groups, authorization
    rules, and schema groups as nested maps keyed by name.

    AUTH POSTURE: local_authentication_enabled defaults to FALSE, so SAS is off and clients
    authenticate with Entra ID (grant senders/receivers the Azure Event Hubs Data Sender or
    Data Receiver role). Authorization rules (SAS) at either level require flipping it to true,
    validated at plan time so the contradiction cannot deploy.

    SKU RULES (validated): Basic allows no extra consumer groups (only $Default), no capture, no
    schema groups, and one day retention. auto_inflate is Standard only. Premium capacity is
    1, 2, 4, 8, or 16 processing units. retention_description (compaction) needs Premium or a
    dedicated cluster.

    IDENTITY: each namespace gets a system-assigned identity unless identity is set.
    identity = { type = "None" } leaves a namespace with no identity; UserAssigned or
    "SystemAssigned, UserAssigned" take identity_ids.
  EOT
  type = map(object({
    sku      = optional(string, "Standard")
    capacity = optional(number, 1)
    tags     = optional(map(string))

    auto_inflate_enabled     = optional(bool, false)
    maximum_throughput_units = optional(number)
    dedicated_cluster_id     = optional(string)

    local_authentication_enabled  = optional(bool, false)
    minimum_tls_version           = optional(string, "1.2")
    public_network_access_enabled = optional(bool, true)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    network_rulesets = optional(object({
      default_action                 = optional(string, "Deny")
      public_network_access_enabled  = optional(bool, true)
      trusted_service_access_enabled = optional(bool, true)
      ip_rules = optional(list(object({
        ip_mask = string
        action  = optional(string, "Allow")
      })), [])
      virtual_network_rules = optional(list(object({
        subnet_id                                       = string
        ignore_missing_virtual_network_service_endpoint = optional(bool, false)
      })), [])
    }))

    authorization_rules = optional(map(object({
      listen = optional(bool, false)
      send   = optional(bool, false)
      manage = optional(bool, false)
    })), {})

    hubs = optional(map(object({
      partition_count   = optional(number, 2)
      message_retention = optional(number, 1)
      status            = optional(string, "Active")

      capture_description = optional(object({
        enabled             = optional(bool, true)
        encoding            = optional(string, "Avro")
        interval_in_seconds = optional(number, 300)
        size_limit_in_bytes = optional(number, 314572800)
        skip_empty_archives = optional(bool, true)

        destination = object({
          name                = optional(string, "EventHubArchive.AzureBlockBlob")
          storage_account_id  = string
          blob_container_name = string
          archive_name_format = optional(string, "{Namespace}/{EventHub}/{PartitionId}/{Year}/{Month}/{Day}/{Hour}/{Minute}/{Second}")
        })
      }))

      retention_description = optional(object({
        cleanup_policy                    = string
        retention_time_in_hours           = optional(number)
        tombstone_retention_time_in_hours = optional(number)
      }))

      consumer_groups = optional(map(object({
        user_metadata = optional(string)
      })), {})

      authorization_rules = optional(map(object({
        listen = optional(bool, false)
        send   = optional(bool, false)
        manage = optional(bool, false)
      })), {})
    })), {})

    schema_groups = optional(map(object({
      schema_compatibility = optional(string, "Forward")
      schema_type          = optional(string, "Avro")
    })), {})

    customer_managed_key = optional(object({
      key_vault_key_ids                 = list(string)
      user_assigned_identity_id         = optional(string)
      infrastructure_encryption_enabled = optional(bool)
    }))

    disaster_recovery_config = optional(object({
      name                 = string
      partner_namespace_id = string
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for n in values(var.namespaces) : contains(["Basic", "Standard", "Premium"], n.sku)])
    error_message = "sku must be Basic, Standard, or Premium."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.sku == "Premium" ? contains([1, 2, 4, 8, 16], n.capacity) : (n.capacity >= 1 && n.capacity <= 40)
    ])
    error_message = "capacity is 1 to 40 throughput units for Basic/Standard, or 1, 2, 4, 8, or 16 processing units for Premium."
  }

  validation {
    condition     = alltrue([for n in values(var.namespaces) : !n.auto_inflate_enabled || n.sku == "Standard"])
    error_message = "auto_inflate_enabled is a Standard sku feature."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.maximum_throughput_units == null || (n.auto_inflate_enabled && try(n.maximum_throughput_units >= 1 && n.maximum_throughput_units <= 40, false))
    ])
    error_message = "maximum_throughput_units (1 to 40) requires auto_inflate_enabled = true."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.namespaces) : concat(
        [for r in values(n.authorization_rules) : !r.manage || (r.listen && r.send)],
        [for h in values(n.hubs) : [for r in values(h.authorization_rules) : !r.manage || (r.listen && r.send)]]
      )
    ]))
    error_message = "an authorization rule with manage = true must also set listen = true and send = true (Azure requires it)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.local_authentication_enabled || (length(n.authorization_rules) == 0 && alltrue([for h in values(n.hubs) : length(h.authorization_rules) == 0]))
    ])
    error_message = "authorization rules are SAS credentials: they require local_authentication_enabled = true on their namespace (the default is false, Entra ID only)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.sku != "Basic" || alltrue([
        for h in values(n.hubs) :
        length(h.consumer_groups) == 0 && h.capture_description == null && h.message_retention == 1
      ])
    ])
    error_message = "Basic sku hubs allow only the $Default consumer group, no capture, and message_retention = 1."
  }

  validation {
    condition     = alltrue([for n in values(var.namespaces) : n.sku != "Basic" || length(n.schema_groups) == 0])
    error_message = "schema groups (schema registry) need the Standard or Premium sku."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : alltrue([
        for h in values(n.hubs) :
        h.capture_description == null ? true : contains(["Avro", "AvroDeflate"], h.capture_description.encoding)
      ])
    ])
    error_message = "capture encoding must be Avro or AvroDeflate."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : alltrue([
        for h in values(n.hubs) :
        h.retention_description == null ? true : contains(["Delete", "Compact"], h.retention_description.cleanup_policy)
      ])
    ])
    error_message = "retention_description cleanup_policy must be Delete or Compact."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.sku == "Premium" || n.dedicated_cluster_id != null || alltrue([for h in values(n.hubs) : h.retention_description == null])
    ])
    error_message = "retention_description (compaction and long retention) needs the Premium sku or a dedicated cluster."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : alltrue([
        for h in values(n.hubs) : h.partition_count >= 1 && h.partition_count <= 32
      ])
    ])
    error_message = "partition_count is 1 to 32 outside dedicated clusters."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : alltrue([
        for h in values(n.hubs) : h.message_retention >= 1 && h.message_retention <= (n.dedicated_cluster_id != null ? 90 : 7)
      ])
    ])
    error_message = "message_retention is 1 to 7 days (up to 90 on a dedicated cluster)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : alltrue([
        for g in values(n.schema_groups) : contains(["None", "Backward", "Forward"], g.schema_compatibility)
      ])
    ])
    error_message = "schema_compatibility must be None, Backward, or Forward."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(n.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : n.identity == null ? true : (
        strcontains(try(n.identity.type, ""), "UserAssigned") ? length(coalesce(try(n.identity.identity_ids, null), [])) > 0 : length(coalesce(try(n.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = alltrue([for n in values(var.namespaces) : n.customer_managed_key == null || try(n.identity.type, "SystemAssigned") != "None"])
    error_message = "a customer managed key needs an identity on the namespace to reach the key vault: leave identity unset (SystemAssigned) or give it a type other than None."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.network_rulesets == null ? true : contains(["Allow", "Deny"], n.network_rulesets.default_action)
    ])
    error_message = "network_rulesets default_action must be Allow or Deny."
  }

  # The provider refuses this too, but on a namespace that exists it does so halfway through the apply,
  # when public network access has already changed.
  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.network_rulesets == null ? true : n.network_rulesets.default_action != "Deny" || length(n.network_rulesets.ip_rules) + length(n.network_rulesets.virtual_network_rules) > 0
    ])
    error_message = "network_rulesets default_action Deny needs at least one of ip_rules or virtual_network_rules. To shut a namespace to the internet altogether, set public_network_access_enabled to false on the namespace and in network_rulesets, with default_action Allow."
  }

  # azurerm 5 no longer accepts TLS 1.0 or 1.1 on a namespace; say so here rather than leave a 4.x
  # value to the provider's generic error.
  validation {
    condition = alltrue([
      for n in values(var.namespaces) : !contains(["1.0", "1.1"], coalesce(n.minimum_tls_version, "1.2"))
    ])
    error_message = "minimum_tls_version 1.0 and 1.1 are not accepted from 5.0.0 (azurerm 5 removed them): use \"1.2\", the default."
  }
}

variable "resource_group_id" {
  description = "Resource id of the resource group the namespaces are created in. The resource group name and subscription are parsed from this id."
  type        = string

  validation {
    condition     = try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group resource id."
  }
}

variable "tags" {
  description = "Tags applied to the namespaces (unless a namespace sets its own)."
  type        = map(string)
  default     = {}
}
