# The endpoint identity: system-assigned unless identity says otherwise, which azurerm 5 cannot
# express (azurerm_monitor_data_collection_endpoint has no identity block) and a network security
# perimeter needs. azapi is mocked; the apply runs let the mock fill in principal ids.

mock_provider "azapi" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"
}

run "identity_defaults_to_system_assigned" {
  command = apply

  variables {
    data_collection_endpoints = {
      "dce-ldo-uks-tst-001" = { public_network_access_enabled = false }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].type == "SystemAssigned" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].identity_ids == null
    )
    error_message = "An endpoint with no identity input should get a system-assigned identity and no identity ids."
  }

  assert {
    condition = (
      output.data_collection_endpoint_principal_ids["dce-ldo-uks-tst-001"] != null &&
      output.data_collection_endpoint_principal_ids["dce-ldo-uks-tst-001"] == azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].principal_id
    )
    error_message = "data_collection_endpoint_principal_ids should give the system identity's principal id."
  }
}

run "identity_none_gives_no_identity" {
  command = apply

  variables {
    data_collection_endpoints = {
      "dce-ldo-uks-tst-001" = {
        public_network_access_enabled = false
        identity                      = { type = "None" }
      }
    }
  }

  assert {
    condition     = azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].type == "None"
    error_message = "identity = { type = \"None\" } should be sent as type None, so ARM removes any identity."
  }

  assert {
    condition     = output.data_collection_endpoint_principal_ids["dce-ldo-uks-tst-001"] == null
    error_message = "An endpoint with no identity should have a null principal id."
  }
}

run "user_assigned_identity_passes_through" {
  command = apply

  variables {
    data_collection_endpoints = {
      "dce-ldo-uks-tst-001" = {
        public_network_access_enabled = false
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
      }

      "dce-ldo-uks-tst-002" = {
        public_network_access_enabled = false
        identity = {
          type         = "SystemAssigned, UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
      }
    }
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].type == "UserAssigned" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].identity[0].identity_ids == tolist(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"])
    )
    error_message = "A user-assigned identity should pass through with its ids."
  }

  assert {
    condition     = output.data_collection_endpoint_principal_ids["dce-ldo-uks-tst-001"] == null
    error_message = "A user-assigned identity alone has no system principal id."
  }

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-002"].identity[0].type == "SystemAssigned, UserAssigned" &&
      length(azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-002"].identity[0].identity_ids) == 1 &&
      output.data_collection_endpoint_principal_ids["dce-ldo-uks-tst-002"] != null
    )
    error_message = "\"SystemAssigned, UserAssigned\" should pass through with its ids and give a system principal id."
  }
}

run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-bad" = { identity = { type = "Managed" } }
    }
  }

  expect_failures = [var.data_collection_endpoints]
}

run "rejects_identity_ids_on_system_assigned" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-bad" = {
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-x"]
        }
      }
    }
  }

  expect_failures = [var.data_collection_endpoints]
}

run "rejects_user_assigned_without_ids" {
  command = plan

  variables {
    data_collection_endpoints = {
      "dce-bad" = { identity = { type = "UserAssigned" } }
    }
  }

  expect_failures = [var.data_collection_endpoints]
}

run "perimeter_access_is_independent_of_identity" {
  command = plan
  variables {
    data_collection_endpoints = {
      "dce-private"     = { public_network_access_enabled = false }
      "dce-perimeter"   = { secured_by_perimeter = true }
      "dce-no-identity" = { secured_by_perimeter = true, public_network_access_enabled = false, identity = { type = "None" } }
    }
  }
  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-private"].body.properties.networkAcls.publicNetworkAccess == "Disabled" &&
      azapi_resource.data_collection_endpoint["dce-perimeter"].body.properties.networkAcls.publicNetworkAccess == "SecuredByPerimeter" &&
      azapi_resource.data_collection_endpoint["dce-no-identity"].body.properties.networkAcls.publicNetworkAccess == "SecuredByPerimeter"
    )
    error_message = "Perimeter access should apply only to the selected endpoints, even without an identity."
  }
}
