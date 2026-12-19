# -------------------------------------------------------------------------------------------------
# Azure Monitor data collection endpoints, rules and associations (Microsoft.Insights), through
# azapi.
#
# The azapi sister of terraform-azurerm-data-collection, with the same inputs and outputs. It
# exists because azurerm 5's azurerm_monitor_data_collection_endpoint has no identity block,
# while ARM takes identity on Microsoft.Insights/dataCollectionEndpoints (2022-06-01 and 2023-03-11
# both have it), and a network security perimeter needs a managed identity on the resources it
# holds.
#
# Every body is written with null for anything the caller left unset or empty, and
# ignore_null_property keeps those keys out of the request.
# -------------------------------------------------------------------------------------------------

locals {
  # System-assigned unless the caller says otherwise: identity = { type = "None" } turns it off,
  # and is sent as type None so ARM removes an identity the endpoint already has.
  endpoint_identities = {
    for k, e in var.data_collection_endpoints : k => {
      type         = e.identity == null ? "SystemAssigned" : e.identity.type
      identity_ids = e.identity == null ? null : (strcontains(e.identity.type, "UserAssigned") ? e.identity.identity_ids : null)
    }
  }

  endpoint_has_system_identity = { for k, i in local.endpoint_identities : k => strcontains(i.type, "SystemAssigned") }

  # A rule without identity is sent as type None, as azurerm does, so an identity added outside
  # Terraform is removed rather than left as drift.
  rule_identities = {
    for k, r in var.data_collection_rules : k => {
      type         = r.identity == null ? "None" : r.identity.type
      identity_ids = r.identity == null ? null : (strcontains(r.identity.type, "UserAssigned") ? r.identity.identity_ids : null)
    }
  }
}

# ARM's dataCollectionEndpoints body: kind at the top, description and
# networkAcls.publicNetworkAccess under properties. The identity goes in azapi's identity block.
resource "azapi_resource" "data_collection_endpoint" {
  for_each = var.data_collection_endpoints

  type      = "Microsoft.Insights/dataCollectionEndpoints@${var.data_collection_endpoint_api_version}"
  name      = each.key
  parent_id = var.resource_group_id
  location  = var.location
  tags      = var.tags

  identity {
    type         = local.endpoint_identities[each.key].type
    identity_ids = local.endpoint_identities[each.key].identity_ids
  }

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

  response_export_values = [
    "properties.immutableId",
    "properties.configurationAccess.endpoint",
    "properties.logsIngestion.endpoint",
    "properties.metricsIngestion.endpoint",
  ]

  # azurerm's timeouts for the same resource.
  timeouts {
    create = "30m"
    read   = "5m"
    update = "30m"
    delete = "30m"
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

    properties = {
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
          for l in each.value.data_sources.iis_logs : {
            name           = l.name
            streams        = l.streams
            logDirectories = l.log_directories == null ? null : (length(l.log_directories) == 0 ? null : l.log_directories)
          }
        ]

        logFiles = length(each.value.data_sources.log_files) == 0 ? null : [
          for l in each.value.data_sources.log_files : {
            name         = l.name
            streams      = l.streams
            filePatterns = l.file_patterns
            format       = l.format
            settings = l.settings == null ? null : {
              text = {
                recordStartTimestampFormat = l.settings.text.record_start_timestamp_format
              }
            }
          }
        ]

        performanceCounters = length(each.value.data_sources.performance_counters) == 0 ? null : [
          for p in each.value.data_sources.performance_counters : {
            name                       = p.name
            streams                    = p.streams
            counterSpecifiers          = p.counter_specifiers
            samplingFrequencyInSeconds = p.sampling_frequency_in_seconds
          }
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
          for s in each.value.data_sources.syslogs : {
            name          = s.name
            streams       = s.streams
            facilityNames = s.facility_names
            logLevels     = s.log_levels
          }
        ]

        windowsEventLogs = length(each.value.data_sources.windows_event_logs) == 0 ? null : [
          for w in each.value.data_sources.windows_event_logs : {
            name         = w.name
            streams      = w.streams
            xPathQueries = w.x_path_queries
          }
        ]

        windowsFirewallLogs = length(each.value.data_sources.windows_firewall_logs) == 0 ? null : [
          for w in each.value.data_sources.windows_firewall_logs : {
            name    = w.name
            streams = w.streams
          }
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
        for f in each.value.data_flows : {
          streams          = f.streams
          destinations     = f.destinations
          builtInTransform = f.built_in_transform
          outputStream     = f.output_stream
          transformKql     = f.transform_kql
        }
      ]
    }
  }

  ignore_null_property      = true
  schema_validation_enabled = var.schema_validation_enabled

  response_export_values = ["properties.immutableId"]

  # azurerm's timeouts for the same resource.
  timeouts {
    create = "30m"
    read   = "5m"
    update = "30m"
    delete = "30m"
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
  response_export_values = []

  # azurerm's timeouts for the same resource.
  timeouts {
    create = "30m"
    read   = "5m"
    update = "30m"
    delete = "30m"
  }
}
