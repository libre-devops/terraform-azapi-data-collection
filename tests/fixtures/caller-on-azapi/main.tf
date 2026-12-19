# The same caller after the switch: only the module source changes. Used only by
# tests/moved_from_azurerm.tftest.hcl.

terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
    # Kept, as a real caller keeps it for its other modules. It also means that, without the moved
    # blocks, the run would destroy the azurerm instances through the mock and create new ones,
    # and the id assertions would fail.
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

variable "resource_group_id" {
  description = "Resource group id."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "target_resource_id" {
  description = "Id of the resource the associations bind to."
  type        = string
}

module "data_collection" {
  source = "../../.."

  resource_group_id = var.resource_group_id
  location          = var.location

  data_collection_endpoints = {
    "dce-ldo-uks-tst-001" = { public_network_access_enabled = false }
  }

  data_collection_rules = {
    "dcr-ldo-uks-tst-001" = {
      kind                     = "Linux"
      data_collection_endpoint = "dce-ldo-uks-tst-001"

      data_sources = {
        syslogs = [{
          name           = "syslog"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["auth"]
          log_levels     = ["Error"]
        }]
      }

      destinations = {
        azure_monitor_metrics = { name = "m" }
      }

      data_flows = [{ streams = ["Microsoft-Syslog"], destinations = ["m"] }]
    }
  }

  data_collection_rule_associations = {
    "dcra-linux-baseline" = {
      target_resource_id = var.target_resource_id
      rule               = "dcr-ldo-uks-tst-001"
    }

    "configurationAccessEndpoint" = {
      target_resource_id = var.target_resource_id
      endpoint           = "dce-ldo-uks-tst-001"
    }
  }
}

output "data_collection_endpoint_ids" {
  description = "Endpoint ids."
  value       = module.data_collection.data_collection_endpoint_ids
}

output "data_collection_rule_ids" {
  description = "Rule ids."
  value       = module.data_collection.data_collection_rule_ids
}

output "data_collection_rule_association_ids" {
  description = "Association ids."
  value       = module.data_collection.data_collection_rule_association_ids
}
