# -------------------------------------------------------------------------------------------------
# Azure Monitor data collection endpoints, rules and associations (Microsoft.Insights), through
# azapi.
#
# The azapi sister of terraform-azurerm-data-collection, with the same inputs and outputs, except
# that an endpoint takes no identity (ARM accepts none on Microsoft.Insights/dataCollectionEndpoints)
# and a rule also takes multi-stage transformations, which azurerm has no arguments for.
#
# Every body is written with null for anything the caller left unset or empty, and
# ignore_null_property keeps those keys out of the request.
#
# azapi drops a planned change when the new body has no value that differs from Azure's, so an input
# that goes from set to unset (a transform_kql filter taken off a flow, say) plans as "No changes"
# and stays in Azure. configSha256 in response_export_values prevents that: it is a hash of the
# inputs, returned as it is in output, and azapi always sends the body when it changes.
# -------------------------------------------------------------------------------------------------

locals {
  # System-assigned unless the caller says otherwise. identity = { type = "None" } is sent as type
  # None rather than left out: ARM keeps an identity the rule already has when a PUT leaves the
  # identity property out.
  rule_identities = {
    for k, r in var.data_collection_rules : k => (
      r.identity == null ? { type = "SystemAssigned", identity_ids = tolist(null) } : r.identity
    )
  }

  # azapi's embedded schema has data collection rules up to 2024-03-11 and refuses any version it does
  # not know, so rules are checked against it only up to there.
  rule_schema_validation_enabled = var.schema_validation_enabled && sort([var.data_collection_rule_api_version, "2024-03-11"])[1] == "2024-03-11"

  # { transformations = [...] }, or {} for a rule without any. The key is left out rather than sent as
  # null because azapi's schema check refuses a key it does not know, null or not. transform
  # on a source or a flow is added in the same way.
  rule_transformations = {
    for k, r in var.data_collection_rules : k => {
      for key, value in {
        transformations = [
          for name, t in r.transformations : {
            name = name
            headerProcessor = {
              processor     = t.header_processor.processor
              configuration = jsondecode(coalesce(t.header_processor.configuration_json, "{}"))
            }
            processors = [
              for p in t.processors : {
                processor     = p.processor
                configuration = jsondecode(p.configuration_json)
              }
            ]
          }
        ]
      } : key => value if length(value) > 0
    }
  }
}

# ARM's dataCollectionEndpoints body: kind at the top, description and
# networkAcls.publicNetworkAccess under properties. No identity block: ARM accepts no managed
# identity on a data collection endpoint.
resource "azapi_resource" "data_collection_endpoint" {
  for_each = var.data_collection_endpoints

  type      = "Microsoft.Insights/dataCollectionEndpoints@${var.data_collection_endpoint_api_version}"
  name      = each.key
  parent_id = var.resource_group_id
  location  = var.location
  tags      = var.tags

  body = {
    kind = each.value.kind

    properties = {
      description = each.value.description

      networkAcls = {
        publicNetworkAccess = each.value.secured_by_perimeter ? "SecuredByPerimeter" : (each.value.public_network_access_enabled ? "Enabled" : "Disabled")
      }
    }
  }

  ignore_null_property      = true
  schema_validation_enabled = var.schema_validation_enabled

  response_export_values = {
    immutableId         = "properties.immutableId"
    configurationAccess = "properties.configurationAccess.endpoint"
    logsIngestion       = "properties.logsIngestion.endpoint"
    metricsIngestion    = "properties.metricsIngestion.endpoint"
    configSha256        = "'${sha256(jsonencode(each.value))}'"
  }

  # The defaults are azurerm's timeouts for the same resource.
  timeouts {
    create = coalesce(each.value.timeouts.create, "30m")
    read   = coalesce(each.value.timeouts.read, "5m")
    update = coalesce(each.value.timeouts.update, "30m")
    delete = coalesce(each.value.timeouts.delete, "30m")
  }
}

# ARM's dataCollectionRules body. The azurerm block names map to ARM's as follows: data_import to
# dataImports.eventHub (one object), iis_log to iisLogs, log_file to logFiles, platform_telemetry
# to platformTelemetry, prometheus_forwarder to prometheusForwarder (label filters as a map),
# syslog to syslog; event_hub and event_hub_direct to the eventHubs and eventHubsDirect arrays,
# monitor_account to monitoringAccounts, storage_blob to storageAccounts, storage_blob_direct to
# storageBlobsDirect, storage_table_direct to storageTablesDirect. Empty lists are sent as null,
# so left out, as azurerm does.
resource "azapi_resource" "data_collection_rule" {
  for_each = var.data_collection_rules

  # One version for every rule, with or without transformations. Azure keeps a rule's transformations
  # when a version older than 2025-05-11 writes it, so removing them only works from a version that
  # knows them.
  type      = "Microsoft.Insights/dataCollectionRules@${var.data_collection_rule_api_version}"
  name      = each.key
  parent_id = var.resource_group_id
  location  = var.location
  tags      = var.tags

  identity {
    type         = local.rule_identities[each.key].type
    identity_ids = local.rule_identities[each.key].identity_ids
  }

  body = {
    kind = each.value.kind

    properties = merge(local.rule_transformations[each.key], {
      description = each.value.description

      # In-module endpoints are referenced by map key, external ones by id, never both (validated).
      dataCollectionEndpointId = (
        each.value.data_collection_endpoint != null
        ? azapi_resource.data_collection_endpoint[each.value.data_collection_endpoint].id
        : each.value.data_collection_endpoint_id
      )

      streamDeclarations = length(each.value.stream_declarations) == 0 ? null : {
        for stream, d in each.value.stream_declarations : stream => {
          columns = [for c in d.columns : { name = c.name, type = c.type }]
        }
      }

      dataSources = each.value.data_sources == null ? null : {
        dataImports = each.value.data_sources.data_import == null ? null : {
          eventHub = {
            name          = each.value.data_sources.data_import.event_hub_data_sources[0].name
            stream        = each.value.data_sources.data_import.event_hub_data_sources[0].stream
            consumerGroup = each.value.data_sources.data_import.event_hub_data_sources[0].consumer_group
          }
        }

        extensions = length(each.value.data_sources.extensions) == 0 ? null : [
          for e in each.value.data_sources.extensions : {
            name              = e.name
            extensionName     = e.extension_name
            streams           = e.streams
            extensionSettings = e.extension_json == null ? null : jsondecode(e.extension_json)
            inputDataSources  = e.input_data_sources
          }
        ]

        iisLogs = length(each.value.data_sources.iis_logs) == 0 ? null : [
          for l in each.value.data_sources.iis_logs : merge({
            name           = l.name
            streams        = l.streams
            logDirectories = l.log_directories == null ? null : (length(l.log_directories) == 0 ? null : l.log_directories)
          }, { for k, v in { transform = l.transform } : k => v if v != null })
        ]

        logFiles = length(each.value.data_sources.log_files) == 0 ? null : [
          for l in each.value.data_sources.log_files : merge({
            name         = l.name
            streams      = l.streams
            filePatterns = l.file_patterns
            format       = l.format
            settings = l.settings == null ? null : {
              text = {
                recordStartTimestampFormat = l.settings.text.record_start_timestamp_format
              }
            }
          }, { for k, v in { transform = l.transform } : k => v if v != null })
        ]

        performanceCounters = length(each.value.data_sources.performance_counters) == 0 ? null : [
          for p in each.value.data_sources.performance_counters : merge({
            name                       = p.name
            streams                    = p.streams
            counterSpecifiers          = p.counter_specifiers
            samplingFrequencyInSeconds = p.sampling_frequency_in_seconds
          }, { for k, v in { transform = p.transform } : k => v if v != null })
        ]

        platformTelemetry = length(each.value.data_sources.platform_telemetries) == 0 ? null : [
          for p in each.value.data_sources.platform_telemetries : {
            name    = p.name
            streams = p.streams
          }
        ]

        prometheusForwarder = length(each.value.data_sources.prometheus_forwarders) == 0 ? null : [
          for p in each.value.data_sources.prometheus_forwarders : {
            name               = p.name
            streams            = p.streams
            labelIncludeFilter = length(p.label_include_filters) == 0 ? null : { for f in p.label_include_filters : f.label => f.value }
          }
        ]

        syslog = length(each.value.data_sources.syslogs) == 0 ? null : [
          for s in each.value.data_sources.syslogs : merge({
            name          = s.name
            streams       = s.streams
            facilityNames = s.facility_names
            logLevels     = s.log_levels
          }, { for k, v in { transform = s.transform } : k => v if v != null })
        ]

        windowsEventLogs = length(each.value.data_sources.windows_event_logs) == 0 ? null : [
          for w in each.value.data_sources.windows_event_logs : merge({
            name         = w.name
            streams      = w.streams
            xPathQueries = w.x_path_queries
          }, { for k, v in { transform = w.transform } : k => v if v != null })
        ]

        windowsFirewallLogs = length(each.value.data_sources.windows_firewall_logs) == 0 ? null : [
          for w in each.value.data_sources.windows_firewall_logs : merge({
            name    = w.name
            streams = w.streams
          }, { for k, v in { transform = w.transform } : k => v if v != null })
        ]
      }

      destinations = {
        azureMonitorMetrics = each.value.destinations.azure_monitor_metrics == null ? null : {
          name = each.value.destinations.azure_monitor_metrics.name
        }

        eventHubs = each.value.destinations.event_hub == null ? null : [{
          name               = each.value.destinations.event_hub.name
          eventHubResourceId = each.value.destinations.event_hub.event_hub_id
        }]

        eventHubsDirect = each.value.destinations.event_hub_direct == null ? null : [{
          name               = each.value.destinations.event_hub_direct.name
          eventHubResourceId = each.value.destinations.event_hub_direct.event_hub_id
        }]

        logAnalytics = length(each.value.destinations.log_analytics) == 0 ? null : [
          for d in each.value.destinations.log_analytics : {
            name                = d.name
            workspaceResourceId = d.workspace_resource_id
          }
        ]

        monitoringAccounts = length(each.value.destinations.monitor_accounts) == 0 ? null : [
          for d in each.value.destinations.monitor_accounts : {
            name              = d.name
            accountResourceId = d.monitor_account_id
          }
        ]

        storageAccounts = length(each.value.destinations.storage_blobs) == 0 ? null : [
          for d in each.value.destinations.storage_blobs : {
            name                     = d.name
            storageAccountResourceId = d.storage_account_id
            containerName            = d.container_name
          }
        ]

        storageBlobsDirect = length(each.value.destinations.storage_blobs_direct) == 0 ? null : [
          for d in each.value.destinations.storage_blobs_direct : {
            name                     = d.name
            storageAccountResourceId = d.storage_account_id
            containerName            = d.container_name
          }
        ]

        storageTablesDirect = length(each.value.destinations.storage_tables_direct) == 0 ? null : [
          for d in each.value.destinations.storage_tables_direct : {
            name                     = d.name
            storageAccountResourceId = d.storage_account_id
            tableName                = d.table_name
          }
        ]
      }

      dataFlows = [
        for f in each.value.data_flows : merge({
          streams          = f.streams
          destinations     = f.destinations
          builtInTransform = f.built_in_transform
          outputStream     = f.output_stream
          transformKql     = f.transform_kql
        }, { for k, v in { transform = f.transform } : k => v if v != null })
      ]
    })
  }

  ignore_null_property      = true
  schema_validation_enabled = local.rule_schema_validation_enabled

  response_export_values = {
    immutableId  = "properties.immutableId"
    configSha256 = "'${sha256(jsonencode(each.value))}'"
  }

  # The defaults are azurerm's timeouts for the same resource.
  timeouts {
    create = coalesce(each.value.timeouts.create, "30m")
    read   = coalesce(each.value.timeouts.read, "5m")
    update = coalesce(each.value.timeouts.update, "30m")
    delete = coalesce(each.value.timeouts.delete, "30m")
  }
}

# An association binds a rule OR an endpoint to the target, never both on one association
# (validated); Azure additionally mandates the name configurationAccessEndpoint for endpoint
# associations, one per target resource. It is an extension resource of the target, so the
# target's id is its parent and it has no location or tags.
resource "azapi_resource" "data_collection_rule_association" {
  for_each = var.data_collection_rule_associations

  type      = "Microsoft.Insights/dataCollectionRuleAssociations@${var.data_collection_rule_association_api_version}"
  name      = each.key
  parent_id = each.value.target_resource_id

  body = {
    properties = {
      description = each.value.description

      dataCollectionRuleId = (
        each.value.rule != null
        ? azapi_resource.data_collection_rule[each.value.rule].id
        : each.value.rule_id
      )

      dataCollectionEndpointId = (
        each.value.endpoint != null
        ? azapi_resource.data_collection_endpoint[each.value.endpoint].id
        : each.value.endpoint_id
      )
    }
  }

  ignore_null_property      = true
  schema_validation_enabled = var.schema_validation_enabled

  # The association's response holds nothing beyond the id azapi already reports.
  response_export_values = {
    configSha256 = "'${sha256(jsonencode(each.value))}'"
  }

  # The defaults are azurerm's timeouts for the same resource.
  timeouts {
    create = coalesce(each.value.timeouts.create, "30m")
    read   = coalesce(each.value.timeouts.read, "5m")
    update = coalesce(each.value.timeouts.update, "30m")
    delete = coalesce(each.value.timeouts.delete, "30m")
  }
}
