variable "data_collection_endpoint_api_version" {
  description = "api-version for Microsoft.Insights/dataCollectionEndpoints. Defaults to 2023-03-11, the oldest version Microsoft Learn lists for a data collection endpoint in a network security perimeter, and the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema_validation_enabled = false or a newer azapi."
  type        = string
  default     = "2023-03-11"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.data_collection_endpoint_api_version))
    error_message = "data_collection_endpoint_api_version must be an Azure api-version such as 2023-03-11."
  }
}

variable "data_collection_endpoints" {
  description = <<-EOT
    Map of data collection endpoints keyed by name (dce-...). Endpoints front the ingestion and
    configuration access paths for data collection rules: rules that use stream declarations,
    log files, IIS logs, or Prometheus forwarding need one, and AMPLS private ingestion scopes
    one. public_network_access_enabled defaults to true because a private endpoint only works
    once an AMPLS (monitor-private-link-scope module) fronts it; flip it off when that plumbing
    exists. An endpoint has no managed identity: ARM accepts none on
    Microsoft.Insights/dataCollectionEndpoints.

    Set secured_by_perimeter = true to select SecuredByPerimeter for this endpoint.
    It takes precedence over public_network_access_enabled. Manage the perimeter association
    separately. The default is false.

    timeouts takes create, read, update and delete; a key left unset uses azurerm's value for the
    same resource (30m to create, update and delete, 5m to read).
  EOT
  type = map(object({
    kind                          = optional(string)
    description                   = optional(string)
    public_network_access_enabled = optional(bool, true)
    secured_by_perimeter          = optional(bool, false)

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for e in values(var.data_collection_endpoints) : e.kind == null ? true : contains(["Linux", "Windows"], e.kind)])
    error_message = "data_collection_endpoints kind must be Linux or Windows when set."
  }
}

variable "data_collection_rule_api_version" {
  description = "api-version for Microsoft.Insights/dataCollectionRules. Defaults to 2023-03-11, the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema_validation_enabled = false or a newer azapi."
  type        = string
  default     = "2023-03-11"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.data_collection_rule_api_version))
    error_message = "data_collection_rule_api_version must be an Azure api-version such as 2023-03-11."
  }
}

variable "data_collection_rule_association_api_version" {
  description = "api-version for Microsoft.Insights/dataCollectionRuleAssociations. Defaults to 2023-03-11, the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema_validation_enabled = false or a newer azapi."
  type        = string
  default     = "2023-03-11"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.data_collection_rule_association_api_version))
    error_message = "data_collection_rule_association_api_version must be an Azure api-version such as 2023-03-11."
  }
}

variable "data_collection_rule_associations" {
  description = <<-EOT
    Map of associations keyed by association name, binding a target resource (VM, VMSS, AKS
    node pool, Arc machine) to a rule or an endpoint. target_resource_id follows the pass-ids
    principle. Reference an in-module rule or endpoint by map key (rule / endpoint) or an
    external one by id (rule_id / endpoint_id); exactly one of the four per association. Azure
    requires an endpoint association to be named configurationAccessEndpoint, one per target.
    timeouts works as it does on data_collection_endpoints.
  EOT
  type = map(object({
    target_resource_id = string

    rule        = optional(string)
    rule_id     = optional(string)
    endpoint    = optional(string)
    endpoint_id = optional(string)

    description = optional(string)

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for a in values(var.data_collection_rule_associations) :
      length([for ref in [a.rule, a.rule_id, a.endpoint, a.endpoint_id] : ref if ref != null]) == 1
    ])
    error_message = "Each association needs exactly one of rule, rule_id, endpoint, or endpoint_id."
  }

  validation {
    condition = alltrue([
      for name, a in var.data_collection_rule_associations :
      (a.endpoint == null && a.endpoint_id == null) || name == "configurationAccessEndpoint"
    ])
    error_message = "Azure requires a data collection ENDPOINT association to be named configurationAccessEndpoint (one per target resource); rule associations are free-form (dcra-<purpose>)."
  }

  validation {
    condition = alltrue([
      for a in values(var.data_collection_rule_associations) :
      a.rule == null || contains(keys(var.data_collection_rules), coalesce(a.rule, "-"))
    ])
    error_message = "rule must reference a key of data_collection_rules."
  }

  validation {
    condition = alltrue([
      for a in values(var.data_collection_rule_associations) :
      a.endpoint == null || contains(keys(var.data_collection_endpoints), coalesce(a.endpoint, "-"))
    ])
    error_message = "endpoint must reference a key of data_collection_endpoints."
  }
}

variable "data_collection_rule_transformations_api_version" {
  description = "api-version for Microsoft.Insights/dataCollectionRules on a rule that has transformations. Defaults to 2025-05-11, the oldest version that takes them. Rules without transformations use data_collection_rule_api_version."
  type        = string
  default     = "2025-05-11"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.data_collection_rule_transformations_api_version))
    error_message = "data_collection_rule_transformations_api_version must be an Azure api-version such as 2025-05-11."
  }

  # Azure does not refuse transformations at an older version, it ignores them.
  validation {
    condition     = sort([var.data_collection_rule_transformations_api_version, "2025-05-11"])[0] == "2025-05-11"
    error_message = "data_collection_rule_transformations_api_version must be 2025-05-11 or later: older versions ignore transformations."
  }
}

variable "data_collection_rules" {
  description = <<-EOT
    Map of data collection rules keyed by name (dcr-...). The full typed surface: data_sources
    (all ten kinds), destinations (all eight kinds), data_flows with optional KQL transforms,
    and stream_declarations keyed by stream name for custom text or JSON streams. Reference an
    in-module endpoint by map key (data_collection_endpoint) or an external one by id
    (data_collection_endpoint_id). CUSTOM TABLE PREREQUISITE: a flow whose output stream is
    Custom-<Table>_CL needs that custom table to already exist in the destination workspace or
    ARM refuses the rule (InvalidPayload, table not available). The Libre DevOps
    log-analytics-workspace module creates custom tables natively (custom_tables, via
    azurerm_log_analytics_workspace_table_custom_log); reference its custom_table_ids so the
    table lands before the rule. ARM takes one event hub under data_import, so
    event_hub_data_sources holds exactly one entry. identity: leave it unset for a
    system-assigned managed identity; { type = "None" } gives the rule no identity; UserAssigned
    or "SystemAssigned, UserAssigned" take identity_ids. timeouts works as it does on
    data_collection_endpoints.

    TRANSFORMATIONS: transform_kql on a data flow is a single KQL query, as in the azurerm module.
    transformations holds multi-stage transformations (an Azure Monitor preview), keyed by name:
    a header_processor and an ordered list of processors, each with its settings as JSON
    (configuration_json = jsonencode({ ... })) exactly as Azure Monitor documents them. Name one in
    transform on a data source to run it on the agent, or in transform on a data flow to run it at
    ingestion. A flow takes transform or transform_kql, not both. A rule with transformations uses
    data_collection_rule_transformations_api_version and is not checked against azapi's embedded
    schema, which does not know that version.
  EOT
  type = map(object({
    kind        = optional(string)
    description = optional(string)

    data_collection_endpoint    = optional(string)
    data_collection_endpoint_id = optional(string)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    stream_declarations = optional(map(object({
      columns = list(object({
        name = string
        type = string
      }))
    })), {})

    data_sources = optional(object({
      data_import = optional(object({
        event_hub_data_sources = list(object({
          name           = string
          stream         = string
          consumer_group = optional(string)
        }))
      }))

      extensions = optional(list(object({
        name               = string
        extension_name     = string
        streams            = list(string)
        extension_json     = optional(string)
        input_data_sources = optional(list(string))
      })), [])

      iis_logs = optional(list(object({
        name            = string
        streams         = list(string)
        log_directories = optional(list(string))
        transform       = optional(string)
      })), [])

      log_files = optional(list(object({
        name          = string
        streams       = list(string)
        file_patterns = list(string)
        format        = optional(string, "text")
        transform     = optional(string)

        settings = optional(object({
          text = object({
            record_start_timestamp_format = string
          })
        }))
      })), [])

      performance_counters = optional(list(object({
        name                          = string
        streams                       = list(string)
        counter_specifiers            = list(string)
        sampling_frequency_in_seconds = optional(number, 60)
        transform                     = optional(string)
      })), [])

      platform_telemetries = optional(list(object({
        name    = string
        streams = list(string)
      })), [])

      prometheus_forwarders = optional(list(object({
        name    = string
        streams = list(string)

        label_include_filters = optional(list(object({
          label = string
          value = string
        })), [])
      })), [])

      syslogs = optional(list(object({
        name           = string
        streams        = list(string)
        facility_names = list(string)
        log_levels     = list(string)
        transform      = optional(string)
      })), [])

      windows_event_logs = optional(list(object({
        name           = string
        streams        = list(string)
        x_path_queries = list(string)
        transform      = optional(string)
      })), [])

      windows_firewall_logs = optional(list(object({
        name      = string
        streams   = list(string)
        transform = optional(string)
      })), [])
    }))

    destinations = object({
      azure_monitor_metrics = optional(object({
        name = string
      }))

      event_hub = optional(object({
        name         = string
        event_hub_id = string
      }))

      event_hub_direct = optional(object({
        name         = string
        event_hub_id = string
      }))

      log_analytics = optional(list(object({
        name                  = string
        workspace_resource_id = string
      })), [])

      monitor_accounts = optional(list(object({
        name               = string
        monitor_account_id = string
      })), [])

      storage_blobs = optional(list(object({
        name               = string
        storage_account_id = string
        container_name     = string
      })), [])

      storage_blobs_direct = optional(list(object({
        name               = string
        storage_account_id = string
        container_name     = string
      })), [])

      storage_tables_direct = optional(list(object({
        name               = string
        storage_account_id = string
        table_name         = string
      })), [])
    })

    data_flows = list(object({
      streams      = list(string)
      destinations = list(string)

      built_in_transform = optional(string)
      output_stream      = optional(string)
      transform          = optional(string)
      transform_kql      = optional(string)
    }))

    # Multi-stage transformations (preview), keyed by the name that transform refers to.
    transformations = optional(map(object({
      header_processor = object({
        processor          = string
        configuration_json = optional(string)
      })

      processors = optional(list(object({
        processor          = string
        configuration_json = string
      })), [])
    })), {})

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for r in values(var.data_collection_rules) : r.kind == null ? true : contains(["Linux", "Windows", "AgentDirectToStore", "WorkspaceTransforms"], r.kind)])
    error_message = "data_collection_rules kind must be Linux, Windows, AgentDirectToStore, or WorkspaceTransforms when set."
  }

  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      r.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(r.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) : r.identity == null ? true : (
        strcontains(try(r.identity.type, ""), "UserAssigned") ? length(coalesce(try(r.identity.identity_ids, null), [])) > 0 : length(coalesce(try(r.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = alltrue([for r in values(var.data_collection_rules) : length(r.data_flows) > 0])
    error_message = "Every data collection rule needs at least one data flow."
  }

  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      !(r.data_collection_endpoint != null && r.data_collection_endpoint_id != null)
    ])
    error_message = "Set data_collection_endpoint (in-module key) or data_collection_endpoint_id (external id), not both."
  }

  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      r.data_collection_endpoint == null || contains(keys(var.data_collection_endpoints), coalesce(r.data_collection_endpoint, "-"))
    ])
    error_message = "data_collection_endpoint must reference a key of data_collection_endpoints."
  }

  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      (
        (r.destinations.azure_monitor_metrics != null ? 1 : 0) +
        (r.destinations.event_hub != null ? 1 : 0) +
        (r.destinations.event_hub_direct != null ? 1 : 0) +
        length(r.destinations.log_analytics) +
        length(r.destinations.monitor_accounts) +
        length(r.destinations.storage_blobs) +
        length(r.destinations.storage_blobs_direct) +
        length(r.destinations.storage_tables_direct)
      ) > 0
    ])
    error_message = "Every data collection rule needs at least one destination."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for pc in(r.data_sources == null ? [] : r.data_sources.performance_counters) :
        pc.sampling_frequency_in_seconds >= 1 && pc.sampling_frequency_in_seconds <= 1800
      ]
    ]))
    error_message = "performance_counters sampling_frequency_in_seconds must be between 1 and 1800."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for pc in(r.data_sources == null ? [] : r.data_sources.performance_counters) :
        !contains(pc.streams, "Microsoft-InsightsMetrics") || pc.sampling_frequency_in_seconds == 60
      ]
    ]))
    error_message = "Counters collected on the Microsoft-InsightsMetrics stream must sample at exactly 60 seconds (ARM refuses anything else with a bare InvalidPayload; caught live)."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for lf in(r.data_sources == null ? [] : r.data_sources.log_files) :
        contains(["text", "json"], lf.format)
      ]
    ]))
    error_message = "log_files format must be text or json."
  }

  # ARM's dataImports.eventHub is a single object. azurerm sends the first entry and drops the
  # rest without a word; this module refuses the list instead of losing an entry.
  validation {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      r.data_sources == null ? true : (r.data_sources.data_import == null ? true : length(r.data_sources.data_import.event_hub_data_sources) == 1)
    ])
    error_message = "data_import.event_hub_data_sources must hold exactly one entry: ARM takes one event hub data source per rule (dataImports.eventHub)."
  }

  # azapi's embedded schema does not know the transformations api-version, so the documented rules
  # for multi-stage transformations are checked here.
  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for t in values(r.transformations) : concat(
          [can(regex("^header\\.[A-Za-z0-9]+$", t.header_processor.processor))],
          [for p in t.processors : can(regex("^[a-z]+\\.[A-Za-z0-9]+$", p.processor)) && !startswith(p.processor, "header.")],
        )
      ]
    ]))
    error_message = "A transformation starts with one header processor (header_processor.processor = \"header.<Name>\"); every entry in processors is another family, written family.Name, such as filter.Basic. Names are case-sensitive."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for t in values(r.transformations) : [
          for c in concat([t.header_processor.configuration_json], t.processors[*].configuration_json) :
          c == null || can(keys(jsondecode(c)))
        ]
      ]
    ]))
    error_message = "configuration_json must be a JSON object: write it as jsonencode({ ... })."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for name in concat(
          r.data_flows[*].transform,
          flatten([
            for source in ["iis_logs", "log_files", "performance_counters", "syslogs", "windows_event_logs", "windows_firewall_logs"] :
            [for s in(r.data_sources == null ? [] : r.data_sources[source]) : s.transform]
          ]),
        ) : name == null || contains(keys(r.transformations), coalesce(name, "-"))
      ]
    ]))
    error_message = "transform must name a key of the same rule's transformations."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for f in r.data_flows : f.transform == null || (f.transform_kql == null && length(f.streams) == 1)
      ]
    ]))
    error_message = "A data flow with transform takes exactly one stream and no transform_kql. To run KQL in a multi-stage transformation, add a transform.KQL processor."
  }

  # On the agent: a header for the source's own data, and no processor that only runs at ingestion.
  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for source in ["iis_logs", "log_files", "performance_counters", "syslogs", "windows_event_logs", "windows_firewall_logs"] : [
          for s in(r.data_sources == null ? [] : r.data_sources[source]) : try(
            !contains(["header.StandardStream", "header.CustomStream"], r.transformations[s.transform].header_processor.processor) &&
            alltrue([for p in r.transformations[s.transform].processors : !contains(["transform.KQL", "scan.SensitiveInfo"], p.processor)]),
            true
          )
        ]
      ]
    ]))
    error_message = "A transformation on a data source runs on the agent: start it with the header for that source (such as header.Syslog) and leave out transform.KQL and scan.SensitiveInfo, which only run at ingestion. Put those in a transformation on the data flow."
  }

  # At ingestion: header.StandardStream or header.CustomStream, naming the stream the flow reads.
  validation {
    condition = alltrue(flatten([
      for r in values(var.data_collection_rules) : [
        for f in r.data_flows : f.transform == null || !contains(keys(r.transformations), coalesce(f.transform, "-")) ? true : (
          contains(["header.StandardStream", "header.CustomStream"], r.transformations[f.transform].header_processor.processor) &&
          contains(f.streams, try(jsondecode(r.transformations[f.transform].header_processor.configuration_json).streamId, "-"))
        )
      ]
    ]))
    error_message = "A transformation on a data flow runs at ingestion: start it with header.StandardStream or header.CustomStream, with the flow's own stream as streamId, as in configuration_json = jsonencode({ streamId = \"Microsoft-Syslog\" })."
  }
}

variable "location" {
  description = "Azure region for the data collection resources."
  type        = string
}

variable "resource_group_id" {
  description = "Id of the resource group to deploy into, used as the parent id of the endpoints and rules (pass the rg module's ids output)."
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+$", var.resource_group_id))
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>."
  }
}

variable "schema_validation_enabled" {
  description = "Validate every request body against the schema embedded in the azapi provider at plan. On by default: azapi's schema knows the default api-versions of all three types. Set it to false to use an api-version newer than the installed azapi knows, which azapi otherwise refuses at plan. A rule with transformations is never checked: azapi does not know its api-version."
  type        = bool
  default     = true
  nullable    = false
}

variable "tags" {
  description = "Tags applied to the endpoints and rules (associations are extension resources and carry no tags)."
  type        = map(string)
  default     = {}
}
