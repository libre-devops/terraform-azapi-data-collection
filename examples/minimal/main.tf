locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-001"
  dce_name = "dce-${var.short}-${var.loc}-${terraform.workspace}-001"
  dcr_name = "dcr-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "log_analytics" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = {
    (local.law_name) = {}
  }
}

# Minimal call: one endpoint and one Linux rule shipping syslog and core performance counters to
# Log Analytics. The call is the same as for terraform-azurerm-data-collection; only the source
# differs. The endpoint gets a system-assigned identity by default. The open_endpoints_are_visible
# check will point out the endpoint's public network access on purpose; the AMPLS pairing that
# earns a private posture is a separate module.
module "data_collection" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  data_collection_endpoints = {
    (local.dce_name) = {}
  }

  data_collection_rules = {
    (local.dcr_name) = {
      kind                     = "Linux"
      data_collection_endpoint = local.dce_name

      data_sources = {
        syslogs = [{
          name           = "syslog-baseline"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["auth", "authpriv", "daemon", "syslog"]
          log_levels     = ["Warning", "Error", "Critical", "Alert", "Emergency"]
        }]

        performance_counters = [{
          name               = "perf-core"
          streams            = ["Microsoft-Perf"]
          counter_specifiers = ["Processor(*)\\% Processor Time", "Memory(*)\\Available MBytes Memory"]
        }]
      }

      destinations = {
        log_analytics = [{
          name                  = "law-central"
          workspace_resource_id = module.log_analytics.workspace_ids[local.law_name]
        }]
      }

      data_flows = [
        {
          streams      = ["Microsoft-Syslog", "Microsoft-Perf"]
          destinations = ["law-central"]
        },
      ]
    }
  }
}
