# Moving from terraform-azurerm-data-collection by changing a module block's source. The first run
# applies a caller of the published azurerm module (5.0.1); the second applies the same caller with
# the source changed to this module, on the same state (state_key). The moved blocks in moved.tf
# take each azurerm instance to its azapi_resource address through azapi's moved-state support,
# which runs offline in the real azapi provider even under a mock. A move keeps each id; had the
# instances been destroyed and created instead, the mock would have given them new random ids.
#
# What a mock cannot show is azapi's own plan for the moved resources (it does not run the real
# provider's plan), so the first live plan after the switch is still the one to read: it should
# show updates in place and no replacement.

mock_provider "azurerm" {}
mock_provider "azapi" {}

variables {
  resource_group_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01"
  location           = "uksouth"
  target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001"
}

run "caller_on_the_azurerm_module" {
  command   = apply
  state_key = "caller"

  module {
    source = "./tests/fixtures/caller-on-azurerm"
  }

  # The ids azurerm would give the resources, which azapi's move parses.
  override_resource {
    target = module.data_collection.azurerm_monitor_data_collection_endpoint.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-ldo-uks-tst-001"
    }
  }

  override_resource {
    target = module.data_collection.azurerm_monitor_data_collection_rule.this
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionRules/dcr-ldo-uks-tst-001"
      immutable_id = "dcr-00000000000000000000000000000001"
    }
  }

  override_resource {
    target = module.data_collection.azurerm_monitor_data_collection_rule_association.this["dcra-linux-baseline"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001/providers/Microsoft.Insights/dataCollectionRuleAssociations/dcra-linux-baseline"
    }
  }

  override_resource {
    target = module.data_collection.azurerm_monitor_data_collection_rule_association.this["configurationAccessEndpoint"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001/providers/Microsoft.Insights/dataCollectionRuleAssociations/configurationAccessEndpoint"
    }
  }

  assert {
    condition     = length(output.data_collection_rule_association_ids) == 2
    error_message = "The azurerm caller should have an endpoint, a rule and two associations in state."
  }
}

run "caller_switches_the_source_to_this_module" {
  command   = apply
  state_key = "caller"

  module {
    source = "./tests/fixtures/caller-on-azapi"
  }

  assert {
    condition     = output.data_collection_endpoint_ids["dce-ldo-uks-tst-001"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionEndpoints/dce-ldo-uks-tst-001"
    error_message = "The endpoint should be moved, keeping its id, not recreated."
  }

  assert {
    condition     = output.data_collection_rule_ids["dcr-ldo-uks-tst-001"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Insights/dataCollectionRules/dcr-ldo-uks-tst-001"
    error_message = "The rule should be moved, keeping its id (and so its immutable id), not recreated."
  }

  assert {
    condition = (
      output.data_collection_rule_association_ids["dcra-linux-baseline"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001/providers/Microsoft.Insights/dataCollectionRuleAssociations/dcra-linux-baseline" &&
      output.data_collection_rule_association_ids["configurationAccessEndpoint"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-dcr-01/providers/Microsoft.Compute/virtualMachines/vm-app-ldo-uks-tst-001/providers/Microsoft.Insights/dataCollectionRuleAssociations/configurationAccessEndpoint"
    )
    error_message = "Both associations should be moved, keeping their ids, not recreated."
  }
}
