# Moves from terraform-azurerm-data-collection. A caller that switches a module block's source from
# libre-devops/data-collection/azurerm to this module keeps every endpoint, rule and association:
# Terraform moves each instance to its azapi_resource address (azapi's moved-state support) rather
# than destroying and recreating it, so a rule keeps its immutable id (the DCR-... in ingestion
# URLs). A caller with no azurerm state is not affected: a moved block with nothing to move does
# nothing. See "Moving from terraform-azurerm-data-collection" in the README.

moved {
  from = azurerm_monitor_data_collection_endpoint.this
  to   = azapi_resource.data_collection_endpoint
}

moved {
  from = azurerm_monitor_data_collection_rule.this
  to   = azapi_resource.data_collection_rule
}

moved {
  from = azurerm_monitor_data_collection_rule_association.this
  to   = azapi_resource.data_collection_rule_association
}

# terraform-azurerm-data-collection 5.1.0 adds each endpoint's identity with an
# azapi_update_resource patch, because azurerm has no identity block for endpoints. This module sets
# the identity on the endpoint itself, so the patch has no counterpart here. Forget it rather than
# destroy it: Terraform drops it from state, and the identity stays on the endpoint.
removed {
  from = azapi_update_resource.data_collection_endpoint_identity

  lifecycle {
    destroy = false
  }
}

# The native endpoint now owns networkAcls.publicNetworkAccess as well.
removed {
  from = azapi_update_resource.endpoint_network_access

  lifecycle {
    destroy = false
  }
}
