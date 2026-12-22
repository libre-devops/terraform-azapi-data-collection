# Multi-stage transformations: the body they produce, the api-version and schema check of the rules
# that use them, and the mistakes caught at plan. azapi is mocked; its config validation still runs.

mock_provider "azapi" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"

  data_collection_rules = {
    # Filtered on the agent, then by KQL at ingestion.
    "dcr-ldo-uks-tst-001" = {
      kind = "Linux"

      data_sources = {
        syslogs = [{
          name           = "syslog"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["*"]
          log_levels     = ["*"]
          transform      = "agent"
        }]
      }

      destinations = {
        log_analytics = [{
          name                  = "law"
          workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"
        }]
      }

      data_flows = [{ streams = ["Microsoft-Syslog"], destinations = ["law"], transform = "ingestion" }]

      transformations = {
        "agent" = {
          header_processor = { processor = "header.Syslog" }
          processors = [{
            processor          = "filter.Basic"
            configuration_json = "{\"any\":[{\"all\":[{\"columnName\":\"Facility\",\"operator\":\"==\",\"value\":\"auth\"}]}]}"
          }]
        }

        "ingestion" = {
          header_processor = { processor = "header.StandardStream", configuration_json = "{\"streamId\":\"Microsoft-Syslog\"}" }
          processors       = [{ processor = "transform.KQL", configuration_json = "{\"expression\":\"source | where ProcessName != 'CRON'\"}" }]
        }
      }
    }

    # No transformations: nothing about it changes.
    "dcr-ldo-uks-tst-002" = {
      destinations = { azure_monitor_metrics = { name = "m" } }
      data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"], transform_kql = "source" }]
    }
  }
}

run "sends_the_transformations_and_what_uses_them" {
  command = plan

  assert {
    condition = jsonencode(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.transformations) == jsonencode([
      {
        name            = "agent"
        headerProcessor = { processor = "header.Syslog", configuration = {} }
        processors      = [{ processor = "filter.Basic", configuration = { any = [{ all = [{ columnName = "Facility", operator = "==", value = "auth" }] }] } }]
      },
      {
        name            = "ingestion"
        headerProcessor = { processor = "header.StandardStream", configuration = { streamId = "Microsoft-Syslog" } }
        processors      = [{ processor = "transform.KQL", configuration = { expression = "source | where ProcessName != 'CRON'" } }]
      },
    ])
    error_message = "Each transformation should be sent with its name, header processor and processors, settings decoded from JSON."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.syslog[0].transform == "agent" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataFlows[0].transform == "ingestion"
    )
    error_message = "The source and the flow should name their transformations."
  }
}

run "only_rules_with_transformations_change_api_version" {
  command = plan

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRules@2025-05-11" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].schema_validation_enabled == false
    )
    error_message = "A rule with transformations should use 2025-05-11 with azapi's schema check off."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].type == "Microsoft.Insights/dataCollectionRules@2023-03-11" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].schema_validation_enabled == true &&
      !can(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.transformations) &&
      !can(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].body.properties.dataFlows[0].transform)
    )
    error_message = "A rule without transformations should keep 2023-03-11, the schema check and a body with neither key."
  }
}

# Every agent source that takes a transform sends it.
run "each_agent_source_takes_a_transform" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_collection_endpoint_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-ldo-uks-tst-001"

        data_sources = {
          iis_logs              = [{ name = "iis", streams = ["Microsoft-W3CIISLog"], transform = "iis" }]
          log_files             = [{ name = "file", streams = ["Custom-App"], file_patterns = ["/var/log/app.log"], transform = "file" }]
          performance_counters  = [{ name = "perf", streams = ["Microsoft-Perf"], counter_specifiers = ["\\Memory\\Available Bytes"], transform = "perf" }]
          windows_event_logs    = [{ name = "event", streams = ["Microsoft-Event"], x_path_queries = ["Security!*"], transform = "event" }]
          windows_firewall_logs = [{ name = "fw", streams = ["Microsoft-WindowsFirewall"], transform = "fw" }]
        }

        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-Event"], destinations = ["m"] }]

        transformations = {
          "event" = { header_processor = { processor = "header.WindowsEvents" } }
          "file"  = { header_processor = { processor = "header.TextLog" } }
          "fw"    = { header_processor = { processor = "header.WindowsFirewallLog" } }
          "iis"   = { header_processor = { processor = "header.IISLog" } }
          "perf"  = { header_processor = { processor = "header.WindowsPerformanceCounters" } }
        }
      }
    }
  }

  assert {
    condition = [
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.iisLogs[0].transform,
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.logFiles[0].transform,
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.performanceCounters[0].transform,
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.windowsEventLogs[0].transform,
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.dataSources.windowsFirewallLogs[0].transform,
    ] == ["iis", "file", "perf", "event", "fw"]
    error_message = "Every agent source should send its transform."
  }

  # Azure refuses a transformation that leaves processors out, but takes an empty list.
  assert {
    condition     = alltrue([for t in azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].body.properties.transformations : length(t.processors) == 0])
    error_message = "A transformation without processors should send an empty list."
  }
}

# azapi plans nothing when an input goes from set to unset, unless something else changes with it.
# The hash of the inputs is that something, so it must differ with and without the filter.
run "the_input_hash_follows_the_inputs" {
  command = plan

  variables {
    data_collection_rules = {
      "filtered" = {
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"], transform_kql = "source | where Val > 0" }]
      }
      "plain" = {
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
      "plain-too" = {
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["filtered"].response_export_values.configSha256 != azapi_resource.data_collection_rule["plain"].response_export_values.configSha256 &&
      azapi_resource.data_collection_rule["plain-too"].response_export_values.configSha256 == azapi_resource.data_collection_rule["plain"].response_export_values.configSha256
    )
    error_message = "The hash should change when transform_kql is removed, and only when an input changes."
  }
}

run "takes_a_newer_transformations_api_version" {
  command = plan

  variables {
    data_collection_rule_transformations_api_version = "2099-01-01"
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRules@2099-01-01"
    error_message = "The transformations api-version input should set the rule's type."
  }
}

# Azure ignores transformations at an older version instead of refusing them.
run "rejects_an_api_version_without_transformations" {
  command = plan

  variables {
    data_collection_rule_transformations_api_version = "2024-03-11"
  }

  expect_failures = [var.data_collection_rule_transformations_api_version]
}

run "rejects_a_source_naming_an_unknown_transformation" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = "nope" }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_flow_naming_an_unknown_transformation" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"], transform = "nope" }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_flow_with_transform_and_transform_kql" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"], transform = "t", transform_kql = "source" }]
        transformations = { "t" = { header_processor = { processor = "header.StandardStream", configuration_json = "{\"streamId\":\"Microsoft-Syslog\"}" }, processors = [{ processor = "transform.KQL", configuration_json = "{\"expression\":\"source\"}" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_transformed_flow_with_two_streams" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog", "Microsoft-Perf"], destinations = ["m"], transform = "t" }]
        transformations = { "t" = { header_processor = { processor = "header.StandardStream", configuration_json = "{\"streamId\":\"Microsoft-Syslog\"}" }, processors = [{ processor = "transform.KQL", configuration_json = "{\"expression\":\"source\"}" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_kql_on_the_agent" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = "t" }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [{ processor = "transform.KQL", configuration_json = "{\"expression\":\"source\"}" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_ingestion_header_on_the_agent" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = "t" }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "header.StandardStream", configuration_json = "{\"streamId\":\"Microsoft-Syslog\"}" }, processors = [] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_agent_header_at_ingestion" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"], transform = "t" }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_an_ingestion_header_for_another_stream" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"], transform = "t" }]
        transformations = { "t" = { header_processor = { processor = "header.StandardStream", configuration_json = "{\"streamId\":\"Microsoft-Event\"}" }, processors = [{ processor = "transform.KQL", configuration_json = "{\"expression\":\"source\"}" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_header_from_another_family" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "filter.Basic" }, processors = [] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_header_among_the_processors" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [{ processor = "header.Syslog", configuration_json = "{}" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_a_configuration_that_is_not_a_json_object" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        data_sources    = { syslogs = [{ name = "s", streams = ["Microsoft-Syslog"], facility_names = ["*"], log_levels = ["*"], transform = null }] }
        destinations    = { azure_monitor_metrics = { name = "m" } }
        data_flows      = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
        transformations = { "t" = { header_processor = { processor = "header.Syslog" }, processors = [{ processor = "filter.Basic", configuration_json = "[]" }] } }
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}
