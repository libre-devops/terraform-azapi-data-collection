output "data_collection_endpoint_principal_ids" {
  description = "Map of endpoint name to the principal id of its system-assigned identity."
  value       = module.data_collection.data_collection_endpoint_principal_ids
}

output "data_collection_endpoints" {
  description = "Endpoint attributes including the ingestion and configuration access endpoints."
  value       = module.data_collection.data_collection_endpoints
}

output "data_collection_rule_association_ids" {
  description = "Map of association name to id."
  value       = module.data_collection.data_collection_rule_association_ids
}

output "data_collection_rule_ids" {
  description = "Map of data collection rule name to id."
  value       = module.data_collection.data_collection_rule_ids
}

output "data_collection_rule_immutable_ids" {
  description = "Map of rule name to the immutable DCR identifier agents use."
  value       = module.data_collection.data_collection_rule_immutable_ids
}
