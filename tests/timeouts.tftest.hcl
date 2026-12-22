# The timeouts on each resource: azurerm's values by default, each key set on its own.

mock_provider "azapi" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location          = "uksouth"

  data_collection_endpoints = {
    "dce-ldo-uks-tst-001" = { public_network_access_enabled = false }
    "dce-ldo-uks-tst-002" = { public_network_access_enabled = false, timeouts = { create = "10m" } }
  }
}

run "defaults_follow_azurerm_and_a_key_can_be_set_alone" {
  command = plan

  assert {
    condition = (
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].timeouts.create == "30m" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-001"].timeouts.read == "5m" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-002"].timeouts.create == "10m" &&
      azapi_resource.data_collection_endpoint["dce-ldo-uks-tst-002"].timeouts.delete == "30m"
    )
    error_message = "Unset timeouts should be azurerm's, and setting one should leave the others."
  }
}
