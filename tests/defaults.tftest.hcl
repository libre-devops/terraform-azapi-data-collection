# Plan-time tests for the module. The azapi provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test
#
# The mock still runs azapi's config validation, so every body is checked against the schema
# embedded in the provider (schema_validation_enabled defaults to true), and ids must be
# real-shaped. The cases are those of terraform-azurerm-data-collection's tests, rewritten for
# azapi, plus the ARM body mapping, the rule identity and the api-version inputs.

mock_provider "azapi" {}

# Real-shaped ids and response values for the apply runs, so the references between resources and
# the outputs read from the response can be checked.
override_resource {
  target = azapi_resource.data_collection_endpoint
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-ldo-uks-tst-001"
    output = {
      immutableId         = "dce-00000000000000000000000000000001"
      configurationAccess = "https://dce-ldo-uks-tst-001-abcd.uksouth-1.handler.control.monitor.azure.com"
      logsIngestion       = "https://dce-ldo-uks-tst-001-abcd.uksouth-1.ingest.monitor.azure.com"
      metricsIngestion    = "https://dce-ldo-uks-tst-001-abcd.uksouth-1.metrics.ingest.monitor.azure.com"
    }
  }
}

override_resource {
  target = azapi_resource.data_collection_rule
  values = {
    id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionRules/dcr-ldo-uks-tst-001"
    output = { immutableId = "dcr-00000000000000000000000000000001" }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"
  tags              = { Environment = "tst" }

  # The newest rule version azapi's schema has, so that every rule body here is checked against it.
  data_collection_rule_api_version = "2024-03-11"

  data_collection_endpoints = {
    "dce-ldo-uks-tst-001" = {}
  }

  # The full typed surface, including everything the live examples leave out: event hub import
  # and destinations, monitor accounts, storage destinations, custom text streams, Prometheus
  # forwarding, IIS and firewall logs.
  data_collection_rules = {
    "dcr-ldo-uks-tst-001" = {
      kind                     = "Linux"
      data_collection_endpoint = "dce-ldo-uks-tst-001"

      stream_declarations = {
        "Custom-AppLog" = {
          columns = [
            { name = "TimeGenerated", type = "datetime" },
            { name = "RawData", type = "string" },
          ]
        }
      }

      data_sources = {
        data_import = {
          event_hub_data_sources = [{
            name   = "evh-import"
            stream = "Custom-AppLog"
          }]
        }

        extensions = [{
          name           = "ext-changetracking"
          extension_name = "ChangeTracking-Linux"
          streams        = ["Microsoft-ConfigurationChange"]
          extension_json = "{\"enableFiles\":true}"
        }]

        log_files = [{
          name          = "applog"
          streams       = ["Custom-AppLog"]
          file_patterns = ["/var/log/app/*.log"]

          settings = {
            text = {
              record_start_timestamp_format = "ISO 8601"
            }
          }
        }]

        performance_counters = [{
          name               = "perf"
          streams            = ["Microsoft-Perf"]
          counter_specifiers = ["Processor(*)\\% Processor Time"]
        }]

        platform_telemetries = [{
          name    = "telemetry"
          streams = ["Microsoft.Cache/redis:Metrics-Group-All"]
        }]

        prometheus_forwarders = [{
          name    = "prom"
          streams = ["Microsoft-PrometheusMetrics"]

          label_include_filters = [{
            label = "microsoft_metrics_include_label"
            value = "scrape-me"
          }]
        }]

        syslogs = [{
          name           = "syslog"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["auth"]
          log_levels     = ["Error"]
        }]
      }

      destinations = {
        azure_monitor_metrics = { name = "metrics" }

        event_hub = {
          name         = "evh-out"
          event_hub_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-001/eventhubs/evh-ldo-uks-tst-001"
        }

        log_analytics = [{
          name                  = "law"
          workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"
        }]

        monitor_accounts = [{
          name               = "amw"
          monitor_account_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Monitor/accounts/amw-ldo-uks-tst-001"
        }]

        storage_blobs = [{
          name               = "blob"
          storage_account_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Storage/storageAccounts/saldoukststdcr001"
          container_name     = "archive"
        }]
      }

      data_flows = [
        {
          streams       = ["Microsoft-Syslog", "Microsoft-Perf"]
          destinations  = ["law"]
          transform_kql = "source"
        },
        {
          streams       = ["Custom-AppLog"]
          destinations  = ["law"]
          output_stream = "Custom-AppLog_CL"
          transform_kql = "source | extend TimeGenerated = now()"
        },
        {
          streams      = ["Microsoft-PrometheusMetrics"]
          destinations = ["amw"]
        },
      ]
    }
  }

  data_collection_rule_associations = {
    "dcra-linux-baseline" = {
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001"
      rule               = "dcr-ldo-uks-tst-001"
    }

    "configurationAccessEndpoint" = {
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001"
      endpoint           = "dce-ldo-uks-tst-001"
    }
  }
}

run "renders_the_full_surface" {
  command = plan

  expect_failures = [check.open_endpoints_are_visible]

  assert {
    condition     = length(azapi_resource.data_collection_endpoint) == 1 && length(azapi_resource.data_collection_rule) == 1 && length(azapi_resource.data_collection_rule_association) == 2
    error_message = "One endpoint, one rule, and two associations should plan."
  }

  assert {
    condition     = length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.syslog) == 1
    error_message = "The syslog data source should render."
  }

  assert {
    condition     = length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.logAnalytics) == 1
    error_message = "The log analytics destination should render."
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].type == "SystemAssigned"
    error_message = "The identity should default to SystemAssigned."
  }

  assert {
    condition     = length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows) == 3
    error_message = "All three data flows should render."
  }
}

# Every input of the full surface lands at the ARM property the REST spec names, with
# azurerm's shape changes: one event hub under dataImports, label filters as a map, the single
# event hub destination as an array, storage_blobs as storageAccounts.
run "maps_the_full_surface_to_the_arm_body" {
  command = apply

  expect_failures = [check.open_endpoints_are_visible]

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRules@2024-03-11" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].name == "dcr-ldo-uks-tst-001" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].parent_id == var.resource_group_id &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].location == "uksouth" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].tags["Environment"] == "tst" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.kind == "Linux"
    )
    error_message = "The rule's type, name, parent, location, tags and kind should come from the inputs."
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataCollectionEndpointId == azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].id
    error_message = "An in-module endpoint key should resolve to the endpoint's id."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.streamDeclarations["Custom-AppLog"].columns[0].name == "TimeGenerated" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.streamDeclarations["Custom-AppLog"].columns[0].type == "datetime" &&
      length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.streamDeclarations["Custom-AppLog"].columns) == 2
    )
    error_message = "Stream declarations should be keyed by stream name, with their columns."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.dataImports.eventHub.name == "evh-import" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.dataImports.eventHub.stream == "Custom-AppLog"
    )
    error_message = "The event hub data source should be the single dataImports.eventHub object."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.extensions[0].extensionName == "ChangeTracking-Linux" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.extensions[0].extensionSettings.enableFiles == true &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.extensions[0].streams[0] == "Microsoft-ConfigurationChange"
    )
    error_message = "An extension's extension_json should be sent as the extensionSettings object."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.logFiles[0].filePatterns[0] == "/var/log/app/*.log" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.logFiles[0].format == "text" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.logFiles[0].settings.text.recordStartTimestampFormat == "ISO 8601"
    )
    error_message = "A log file source should carry its patterns, format (text by default) and timestamp format."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.performanceCounters[0].counterSpecifiers[0] == "Processor(*)\\% Processor Time" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.performanceCounters[0].samplingFrequencyInSeconds == 60
    )
    error_message = "A performance counter source should carry its counters and the 60 second default."
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.platformTelemetry[0].streams[0] == "Microsoft.Cache/redis:Metrics-Group-All"
    error_message = "platform_telemetries should be sent as platformTelemetry."
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.prometheusForwarder[0].labelIncludeFilter["microsoft_metrics_include_label"] == "scrape-me"
    error_message = "Prometheus label filters should be sent as a map of label to value."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.syslog[0].facilityNames[0] == "auth" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.syslog[0].logLevels[0] == "Error"
    )
    error_message = "A syslog source should carry its facilities and levels."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.iisLogs == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.windowsEventLogs == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.windowsFirewallLogs == null
    )
    error_message = "Data source kinds left empty should be null, so ignore_null_property leaves them out."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.azureMonitorMetrics.name == "metrics" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.eventHubs[0].name == "evh-out" &&
      endswith(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.eventHubs[0].eventHubResourceId, "/eventhubs/evh-ldo-uks-tst-001") &&
      endswith(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.logAnalytics[0].workspaceResourceId, "/workspaces/log-ldo-uks-tst-001") &&
      endswith(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.monitoringAccounts[0].accountResourceId, "/accounts/amw-ldo-uks-tst-001") &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.storageAccounts[0].containerName == "archive" &&
      endswith(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.destinations.storageAccounts[0].storageAccountResourceId, "/storageAccounts/saldoukststdcr001")
    )
    error_message = "Destinations should map to azureMonitorMetrics, eventHubs, logAnalytics, monitoringAccounts and storageAccounts."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows[1].outputStream == "Custom-AppLog_CL" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows[1].transformKql == "source | extend TimeGenerated = now()" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows[2].destinations[0] == "amw" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows[2].transformKql == null
    )
    error_message = "Data flows should carry their streams, destinations, output stream and transform."
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionEndpoints@2023-03-11" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].body.properties.networkAcls.publicNetworkAccess == "Enabled" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].body.kind == null &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].body.properties.description == null
    )
    error_message = "The endpoint should default to public network access Enabled and leave kind and description out."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule_association["dcra-linux-baseline"].type == "Microsoft.Insights/dataCollectionRuleAssociations@2023-03-11" &&
      azapi_resource.data_collection_rule_association["dcra-linux-baseline"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001" &&
      azapi_resource.data_collection_rule_association["dcra-linux-baseline"].body.properties.dataCollectionRuleId == azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].id &&
      azapi_resource.data_collection_rule_association["dcra-linux-baseline"].body.properties.dataCollectionEndpointId == null
    )
    error_message = "A rule association should hang off the target resource and carry only the rule id."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule_association["configurationAccessEndpoint"].name == "configurationAccessEndpoint" &&
      azapi_resource.data_collection_rule_association["configurationAccessEndpoint"].body.properties.dataCollectionEndpointId == azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].id &&
      azapi_resource.data_collection_rule_association["configurationAccessEndpoint"].body.properties.dataCollectionRuleId == null
    )
    error_message = "An endpoint association should carry only the endpoint id."
  }

  assert {
    condition = (
      output.data_collection_rule_immutable_ids["dcr-ldo-uks-tst-001"] == "dcr-00000000000000000000000000000001" &&
      output.data_collection_endpoints["dce-ldo-uks-tst-001"].immutable_id == "dce-00000000000000000000000000000001" &&
      output.data_collection_endpoints["dce-ldo-uks-tst-001"].logs_ingestion_endpoint == "https://dce-ldo-uks-tst-001-abcd.uksouth-1.ingest.monitor.azure.com" &&
      output.data_collection_endpoints["dce-ldo-uks-tst-001"].configuration_access_endpoint == "https://dce-ldo-uks-tst-001-abcd.uksouth-1.handler.control.monitor.azure.com" &&
      output.data_collection_endpoints["dce-ldo-uks-tst-001"].metrics_ingestion_endpoint == "https://dce-ldo-uks-tst-001-abcd.uksouth-1.metrics.ingest.monitor.azure.com"
    )
    error_message = "The immutable ids and the endpoint URLs should be read from the response."
  }

  assert {
    condition = (
      output.data_collection_endpoint_ids_zipmap["dce-ldo-uks-tst-001"].name == "dce-ldo-uks-tst-001" &&
      output.data_collection_rule_ids_zipmap["dcr-ldo-uks-tst-001"].id == output.data_collection_rule_ids["dcr-ldo-uks-tst-001"] &&
      length(output.data_collection_rule_association_ids) == 2 &&
      output.data_collection_rule_identities["dcr-ldo-uks-tst-001"].principal_id != null
    )
    error_message = "The id, zipmap and identity outputs should keep the azurerm module's shapes."
  }
}

# The data sources and destinations the full surface leaves out: IIS, Windows event and firewall
# logs, event hub direct, direct storage, an extension with no settings, and a user-assigned rule
# identity.
run "maps_the_rest_of_the_surface" {
  command = apply

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-ldo-uks-tst-002" = {
        kind                        = "Windows"
        description                 = "Windows sources and direct destinations."
        data_collection_endpoint_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-external"

        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }

        data_sources = {
          data_import = {
            event_hub_data_sources = [{
              name           = "evh-import"
              stream         = "Custom-AppLog"
              consumer_group = "dcr"
            }]
          }

          extensions = [{
            name               = "ext-security"
            extension_name     = "SecurityExtension"
            streams            = ["Microsoft-Event"]
            input_data_sources = ["winevt"]
          }]

          iis_logs = [{
            name            = "iis"
            streams         = ["Microsoft-W3CIISLog"]
            log_directories = ["C:\\inetpub\\logs\\LogFiles\\W3SVC1"]
          }]

          windows_event_logs = [{
            name           = "winevt"
            streams        = ["Microsoft-Event"]
            x_path_queries = ["System!*[System[(Level=1 or Level=2)]]"]
          }]

          windows_firewall_logs = [{
            name    = "firewall"
            streams = ["Microsoft-ASimNetworkSessionLogs-WindowsFirewall"]
          }]
        }

        destinations = {
          event_hub_direct = {
            name         = "evh-direct"
            event_hub_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-001/eventhubs/evh-ldo-uks-tst-002"
          }

          storage_blobs_direct = [{
            name               = "blob-direct"
            storage_account_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Storage/storageAccounts/saldoukststdcr001"
            container_name     = "direct"
          }]

          storage_tables_direct = [{
            name               = "table-direct"
            storage_account_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Storage/storageAccounts/saldoukststdcr001"
            table_name         = "events"
          }]
        }

        data_flows = [{
          streams            = ["Microsoft-Event"]
          destinations       = ["evh-direct", "blob-direct", "table-direct"]
          built_in_transform = "BuiltInTransform"
        }]
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.description == "Windows sources and direct destinations." &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataCollectionEndpointId == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-external"
    )
    error_message = "The description and an external endpoint id should pass through."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].identity[0].type == "UserAssigned" &&
      length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].identity[0].identity_ids) == 1
    )
    error_message = "A user-assigned rule identity should pass through with its ids."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.dataImports.eventHub.consumerGroup == "dcr" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.extensions[0].extensionSettings == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.extensions[0].inputDataSources[0] == "winevt" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.iisLogs[0].logDirectories[0] == "C:\\inetpub\\logs\\LogFiles\\W3SVC1" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.windowsEventLogs[0].xPathQueries[0] == "System!*[System[(Level=1 or Level=2)]]" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataSources.windowsFirewallLogs[0].name == "firewall"
    )
    error_message = "The consumer group, extension inputs, IIS directories, XPath queries and firewall logs should map."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.destinations.eventHubsDirect[0].name == "evh-direct" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.destinations.storageBlobsDirect[0].containerName == "direct" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.destinations.storageTablesDirect[0].tableName == "events" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.destinations.logAnalytics == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataFlows[0].builtInTransform == "BuiltInTransform"
    )
    error_message = "Direct destinations and a built-in transform should map; empty destination kinds should be null."
  }
}

# A rule with identity = { type = "None" } is sent as type None, and the identities output leaves
# it out.
run "rule_with_identity_none_is_sent_as_none" {
  command = apply

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-ldo-uks-tst-003" = {
        identity = { type = "None" }
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-003"].identity[0].type == "None"
    error_message = "A rule with identity type None should be sent as type None."
  }

  assert {
    condition     = length(output.data_collection_rule_identities) == 0
    error_message = "A rule without identity should not appear in data_collection_rule_identities."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-003"].body.kind == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-003"].body.properties.dataSources == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-003"].body.properties.streamDeclarations == null &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-003"].body.properties.dataCollectionEndpointId == null
    )
    error_message = "Unset kind, data sources, stream declarations and endpoint should be null, so left out of the request."
  }
}

run "endpoint_disabled_public_access_passes_the_check" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-ldo-uks-tst-001" = { public_network_access_enabled = false }
    }
  }

  assert {
    condition     = azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].body.properties.networkAcls.publicNetworkAccess == "Disabled"
    error_message = "Public network access should be disabled when requested."
  }
}

# External rule and endpoint ids pass straight through to the association.
run "associations_take_external_ids" {
  command = plan

  variables {
    data_collection_endpoints = {}
    data_collection_rules     = {}

    data_collection_rule_associations = {
      "dcra-external" = {
        target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm-x"
        rule_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/dataCollectionRules/dcr-x"
        description        = "External rule."
      }

      "configurationAccessEndpoint" = {
        target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm-x"
        endpoint_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/dataCollectionEndpoints/dce-x"
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule_association["dcra-external"].body.properties.dataCollectionRuleId == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/dataCollectionRules/dcr-x" &&
      azapi_resource.data_collection_rule_association["dcra-external"].body.properties.description == "External rule." &&
      azapi_resource.data_collection_rule_association["configurationAccessEndpoint"].body.properties.dataCollectionEndpointId == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/dataCollectionEndpoints/dce-x"
    )
    error_message = "External rule and endpoint ids should pass through to the association body."
  }
}

run "rejects_a_bad_endpoint_kind" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-bad" = { kind = "Solaris" }
    }
    data_collection_rules             = {}
    data_collection_rule_associations = {}
  }

  expect_failures = [var.data_collection_endpoints]
}

run "rejects_a_bad_rule_kind" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        kind = "Plan9"
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_rule_with_no_destination" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        destinations = {}
        data_flows   = [{ streams = ["Microsoft-Syslog"], destinations = ["law"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_both_endpoint_key_and_id" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        data_collection_endpoint    = "dce-ldo-uks-tst-001"
        data_collection_endpoint_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/dataCollectionEndpoints/dce-x"
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_unknown_endpoint_key" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        data_collection_endpoint = "dce-absent"
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_out_of_range_sampling_frequency" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        data_sources = {
          performance_counters = [{
            name                          = "perf"
            streams                       = ["Microsoft-Perf"]
            counter_specifiers            = ["Processor(*)\\% Processor Time"]
            sampling_frequency_in_seconds = 3600
          }]
        }
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Microsoft-Perf"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

# ARM's dataImports.eventHub is one object; azurerm would send the first entry and drop the rest.
run "rejects_more_than_one_event_hub_data_source" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-bad" = {
        data_sources = {
          data_import = {
            event_hub_data_sources = [
              { name = "evh-a", stream = "Custom-A" },
              { name = "evh-b", stream = "Custom-B" },
            ]
          }
        }
        destinations = {
          azure_monitor_metrics = { name = "m" }
        }
        data_flows = [{ streams = ["Custom-A"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_association_with_rule_and_endpoint" {
  command = plan

  variables {
    data_collection_endpoints = {}
    data_collection_rules     = {}

    data_collection_rule_associations = {
      "dcra-bad" = {
        target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm-x"
        rule               = "dcr-ldo-uks-tst-001"
        endpoint           = "dce-ldo-uks-tst-001"
      }
    }
  }

  expect_failures = [var.data_collection_rule_associations]
}

run "rejects_a_misnamed_endpoint_association" {
  command = plan

  variables {
    data_collection_endpoints = {}
    data_collection_rules     = {}

    data_collection_rule_associations = {
      "dcra-endpoint-access" = {
        target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm-x"
        endpoint           = "dce-ldo-uks-tst-001"
      }
    }
  }

  expect_failures = [var.data_collection_rule_associations]
}

run "rejects_a_resource_group_id_of_another_type" {
  command = plan

  variables {
    resource_group_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm-x"
    data_collection_endpoints         = {}
    data_collection_rules             = {}
    data_collection_rule_associations = {}
  }

  expect_failures = [var.resource_group_id]
}

run "warns_when_ingestion_sources_have_no_endpoint" {
  command = plan

  variables {
    data_collection_endpoints         = {}
    data_collection_rule_associations = {}
    data_collection_rules = {
      "dcr-needs-dce" = {
        stream_declarations = {
          "Custom-AppLog" = {
            columns = [{ name = "TimeGenerated", type = "datetime" }]
          }
        }
        data_sources = {
          log_files = [{
            name          = "applog"
            streams       = ["Custom-AppLog"]
            file_patterns = ["/var/log/app/*.log"]
          }]
        }
        destinations = {
          log_analytics = [{
            name                  = "law"
            workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log-x"
          }]
        }
        data_flows = [{ streams = ["Custom-AppLog"], destinations = ["law"], output_stream = "Custom-AppLog_CL", transform_kql = "source" }]
      }
    }
  }

  expect_failures = [check.rules_needing_an_endpoint_have_one]
}
