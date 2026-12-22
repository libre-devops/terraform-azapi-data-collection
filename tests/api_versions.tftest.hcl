# The api-version inputs: one per resource type, used in each resource's type, and checked for
# shape. azapi is mocked.

mock_provider "azapi" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"

  data_collection_endpoints = {
    "dce-ldo-uks-tst-001" = { public_network_access_enabled = false }
  }

  data_collection_rules = {
    "dcr-ldo-uks-tst-001" = {
      destinations = {
        azure_monitor_metrics = { name = "m" }
      }
      data_flows = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
    }
  }

  data_collection_rule_associations = {
    "dcra-ldo-uks-tst-001" = {
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001"
      rule               = "dcr-ldo-uks-tst-001"
    }
  }
}

run "defaults" {
  command = plan

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionEndpoints@2023-03-11" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRules@2025-05-11" &&
      azapi_resource.data_collection_rule_association["dcra-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRuleAssociations@2023-03-11"
    )
    error_message = "Rules should default to 2025-05-11, endpoints and associations to 2023-03-11."
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].schema_validation_enabled == true &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].schema_validation_enabled == false &&
      azapi_resource.data_collection_rule_association["dcra-ldo-uks-tst-001"].schema_validation_enabled == true
    )
    error_message = "Schema validation should be on by default, except for rules, whose default version azapi does not know."
  }
}

run "rules_on_a_version_azapi_knows_are_checked" {
  command = plan

  variables {
    data_collection_rule_api_version = "2024-03-11"
  }

  assert {
    condition     = azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].schema_validation_enabled == true
    error_message = "A rule on 2024-03-11 or older should be checked against azapi's schema."
  }
}

# A version newer than azapi's embedded schema knows plans once schema validation is off (with it
# on, azapi refuses the version at plan).
run "takes_each_api_version_with_schema_validation_off" {
  command = plan

  variables {
    data_collection_endpoint_api_version         = "2099-01-01"
    data_collection_rule_api_version             = "2099-02-01-preview"
    data_collection_rule_association_api_version = "2099-03-01"
    schema_validation_enabled                    = false
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionEndpoints@2099-01-01" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRules@2099-02-01-preview" &&
      azapi_resource.data_collection_rule_association["dcra-ldo-uks-tst-001"].type == "Microsoft.Insights/dataCollectionRuleAssociations@2099-03-01" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].schema_validation_enabled == false
    )
    error_message = "Each api-version input should set its own resource's type."
  }
}

run "rejects_a_malformed_endpoint_api_version" {
  command = plan

  variables {
    data_collection_endpoint_api_version = "latest"
  }

  expect_failures = [var.data_collection_endpoint_api_version]
}

run "rejects_a_malformed_rule_api_version" {
  command = plan

  variables {
    data_collection_rule_api_version = "2023-3-11"
  }

  expect_failures = [var.data_collection_rule_api_version]
}

run "rejects_a_malformed_association_api_version" {
  command = plan

  variables {
    data_collection_rule_association_api_version = "2023-03-11-beta"
  }

  expect_failures = [var.data_collection_rule_association_api_version]
}
