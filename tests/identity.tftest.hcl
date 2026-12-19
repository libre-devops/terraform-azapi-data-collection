# Managed identity: a rule is system-assigned unless identity says otherwise; an endpoint has no
# identity, since ARM accepts none on Microsoft.Insights/dataCollectionEndpoints. azapi is mocked;
# the apply runs let the mock fill in principal ids.

mock_provider "azapi" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"
}

run "rule_identity_defaults_to_system_assigned" {
  command = apply

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].type == "SystemAssigned" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].identity_ids == null
    )
    error_message = "A rule with no identity input should get a system-assigned identity and no identity ids."
  }

  assert {
    condition = (
      output.data_collection_rule_identities["dcr-ldo-uks-tst-001"].principal_id != null &&
      output.data_collection_rule_identities["dcr-ldo-uks-tst-001"].principal_id == azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].principal_id
    )
    error_message = "data_collection_rule_identities should give the system identity's principal id."
  }
}

run "rule_identity_none_gives_no_identity" {
  command = apply

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        identity     = { type = "None" }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].type == "None" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].identity_ids == null
    )
    error_message = "identity = { type = \"None\" } should be sent as type None with no ids, so ARM removes an identity the rule has."
  }

  assert {
    condition     = length(output.data_collection_rule_identities) == 0
    error_message = "A rule with no identity should not appear in data_collection_rule_identities."
  }
}

run "rule_user_assigned_identity_passes_through" {
  command = apply

  variables {
    data_collection_rules = {
      "dcr-ldo-uks-tst-001" = {
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }

      "dcr-ldo-uks-tst-002" = {
        identity = {
          type         = "SystemAssigned, UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].type == "UserAssigned" &&
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-001"].identity[0].identity_ids == tolist(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"])
    )
    error_message = "A user-assigned identity should pass through with its ids."
  }

  assert {
    condition = (
      azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].identity[0].type == "SystemAssigned, UserAssigned" &&
      length(azapi_resource.data_collection_rule["dcr-ldo-uks-tst-002"].identity[0].identity_ids) == 1
    )
    error_message = "\"SystemAssigned, UserAssigned\" should pass through with its ids."
  }
}

run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-bad" = {
        identity     = { type = "Managed" }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_identity_ids_on_system_assigned" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-bad" = {
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-x"]
        }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

run "rejects_user_assigned_without_ids" {
  command = plan

  variables {
    data_collection_rules = {
      "dcr-bad" = {
        identity     = { type = "UserAssigned" }
        destinations = { azure_monitor_metrics = { name = "m" } }
        data_flows   = [{ streams = ["Microsoft-InsightsMetrics"], destinations = ["m"] }]
      }
    }
  }

  expect_failures = [var.data_collection_rules]
}

# An endpoint never gets an identity block. An identity a caller set on an endpoint for an earlier
# release is dropped by Terraform's type conversion, so the call still plans.
run "endpoint_has_no_identity" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-default"     = { public_network_access_enabled = false }
      "dce-old-caller"  = { public_network_access_enabled = false, identity = { type = "SystemAssigned" } }
      "dce-perimeter"   = { secured_by_perimeter = true }
      "dce-old-opt-out" = { secured_by_perimeter = true, public_network_access_enabled = false, identity = { type = "None" } }
    }
  }

  assert {
    condition = alltrue([
      for k in ["dce-default", "dce-old-caller", "dce-perimeter", "dce-old-opt-out"] :
      length(azapi_resource.data_collection_endpoint[k].identity) == 0
    ])
    error_message = "No data collection endpoint should have an identity block."
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-default"].body.properties.networkAcls.publicNetworkAccess == "Disabled" &&
      azapi_resource.data_collection_endpoint["dce-perimeter"].body.properties.networkAcls.publicNetworkAccess == "SecuredByPerimeter" &&
      azapi_resource.data_collection_endpoint["dce-old-opt-out"].body.properties.networkAcls.publicNetworkAccess == "SecuredByPerimeter"
    )
    error_message = "Perimeter access should apply only to the selected endpoints."
  }
}
