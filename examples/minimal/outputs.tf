output "data_collection_endpoint_ids" {
  description = "Map of data collection endpoint name to id."
  value       = module.data_collection.data_collection_endpoint_ids
}

output "data_collection_rule_ids" {
  description = "Map of data collection rule name to id."
  value       = module.data_collection.data_collection_rule_ids
}
