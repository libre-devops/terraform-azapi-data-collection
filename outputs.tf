output "data_collection_endpoint_ids" {
  description = "Map of data collection endpoint name to its id."
  value       = { for k, v in azapi_resource.data_collection_endpoint : k => v.id }
}

output "data_collection_endpoint_ids_zipmap" {
  description = "Map of data collection endpoint name to {name, id} for easy composition."
  value       = { for k, v in azapi_resource.data_collection_endpoint : k => { name = v.name, id = v.id } }
}

output "data_collection_endpoint_principal_ids" {
  description = "Map of data collection endpoint name to the principal id of its system-assigned identity, null where the endpoint has none (identity type None or UserAssigned)."
  value = {
    for k, v in azapi_resource.data_collection_endpoint : k => (
      local.endpoint_has_system_identity[k] ? try(v.identity[0].principal_id, null) : null
    )
  }
}

output "data_collection_endpoints" {
  description = "Map of endpoint name to its useful attributes: id, immutable id, and the configuration access, logs ingestion, and metrics ingestion endpoints."
  value = { for k, v in azapi_resource.data_collection_endpoint : k => {
    id                            = v.id
    immutable_id                  = try(v.output.properties.immutableId, null)
    configuration_access_endpoint = try(v.output.properties.configurationAccess.endpoint, null)
    logs_ingestion_endpoint       = try(v.output.properties.logsIngestion.endpoint, null)
    metrics_ingestion_endpoint    = try(v.output.properties.metricsIngestion.endpoint, null)
  } }
}

output "data_collection_rule_association_ids" {
  description = "Map of association name to its id."
  value       = { for k, v in azapi_resource.data_collection_rule_association : k => v.id }
}

# A rule left without identity is sent as type None, so the filter is the input rather than the
# presence of an identity block.
output "data_collection_rule_identities" {
  description = "Map of rule name to its managed identity principal and tenant ids, for rules that have one."
  value = { for k, v in azapi_resource.data_collection_rule : k => {
    principal_id = try(v.identity[0].principal_id, null)
    tenant_id    = try(v.identity[0].tenant_id, null)
  } if var.data_collection_rules[k].identity != null }
}

output "data_collection_rule_ids" {
  description = "Map of data collection rule name to its id."
  value       = { for k, v in azapi_resource.data_collection_rule : k => v.id }
}

output "data_collection_rule_ids_zipmap" {
  description = "Map of data collection rule name to {name, id} for easy composition."
  value       = { for k, v in azapi_resource.data_collection_rule : k => { name = v.name, id = v.id } }
}

output "data_collection_rule_immutable_ids" {
  description = "Map of rule name to its immutable id (the DCR-... identifier agents and ingestion APIs use)."
  value       = { for k, v in azapi_resource.data_collection_rule : k => try(v.output.properties.immutableId, null) }
}
