locals {
  location  = lookup(var.regions, var.loc, "uksouth")
  rg_name   = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  vnet_name = "vnet-${var.short}-${var.loc}-${terraform.workspace}-002"
  law_name  = "log-${var.short}-${var.loc}-${terraform.workspace}-002"
  vm_name   = "vm-app-${var.short}-${var.loc}-${terraform.workspace}-001"
  dce_name  = "dce-${var.short}-${var.loc}-${terraform.workspace}-002"
  dcr_linux = "dcr-${var.short}-${var.loc}-${terraform.workspace}-002"
  dcr_win   = "dcr-${var.short}-${var.loc}-${terraform.workspace}-003"
  dcr_multi = "dcr-${var.short}-${var.loc}-${terraform.workspace}-004"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azapi-data-collection" }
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

# The association target: a small Linux VM (the subscription only carries v6 capacity; zones are
# not spread to dodge OverconstrainedZonalAllocationRequest).
module "network" {
  source  = "libre-devops/network/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  vnet_name     = local.vnet_name
  address_space = ["10.70.0.0/24"]

  subnets = {
    "snet-app-${local.vnet_name}" = {
      address_prefixes = ["10.70.0.0/27"]
    }
  }
}

module "linux_vm" {
  source  = "libre-devops/linux-vm/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  linux_virtual_machines = {
    (local.vm_name) = {
      size                = "Standard_D2lds_v6"
      admin_username      = "azureuser"
      source_image_simple = "Ubuntu2404"
      subnet_id           = module.network.subnet_ids["snet-app-${local.vnet_name}"]
      admin_ssh_keys = [{
        public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example"
      }]
    }
  }
}

# Complete call: an endpoint plus Linux and Windows rules covering the live-appliable surface
# (syslog, performance counters, windows event logs, transforms; Log Analytics and Azure Monitor
# metrics destinations), with both association kinds on the VM. The sources and destinations
# that need extra estate or special kinds (event hubs, monitor accounts, storage, custom text
# streams) are exercised in the mocked tests instead. Each rule gets the module's default
# system-assigned identity; the principal ids are in the data_collection_rule_identities output.
module "data_collection" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  data_collection_endpoints = {
    (local.dce_name) = {
      kind        = "Linux"
      description = "Configuration access and ingestion endpoint for the Linux estate."
    }
  }

  data_collection_rules = {
    (local.dcr_linux) = {
      kind                     = "Linux"
      description              = "Linux baseline: syslog and core performance counters into Log Analytics and platform metrics."
      data_collection_endpoint = local.dce_name

      data_sources = {
        syslogs = [{
          name           = "syslog-baseline"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["auth", "authpriv", "cron", "daemon", "kern", "syslog"]
          log_levels     = ["Info", "Notice", "Warning", "Error", "Critical", "Alert", "Emergency"]
        }]

        performance_counters = [{
          name                          = "perf-core"
          streams                       = ["Microsoft-Perf", "Microsoft-InsightsMetrics"]
          counter_specifiers            = ["Processor(*)\\% Processor Time", "Memory(*)\\Available MBytes Memory", "Logical Disk(*)\\% Free Space"]
          sampling_frequency_in_seconds = 60
        }]
      }

      destinations = {
        azure_monitor_metrics = {
          name = "platform-metrics"
        }

        log_analytics = [{
          name                  = "law-central"
          workspace_resource_id = module.log_analytics.workspace_ids[local.law_name]
        }]
      }

      data_flows = [
        {
          streams      = ["Microsoft-Syslog"]
          destinations = ["law-central"]
          # An identity transform showing where ingestion-time KQL lives; probe-proven live.
          transform_kql = "source"
        },
        {
          streams      = ["Microsoft-Perf"]
          destinations = ["law-central"]
        },
        {
          streams      = ["Microsoft-InsightsMetrics"]
          destinations = ["platform-metrics"]
        },
      ]
    }

    (local.dcr_win) = {
      kind        = "Windows"
      description = "Windows baseline: security and system event logs into Log Analytics."

      data_sources = {
        windows_event_logs = [{
          name    = "winevt-baseline"
          streams = ["Microsoft-Event"]
          x_path_queries = [
            "Security!*[System[(band(Keywords,13510798882111488))]]",
            "System!*[System[(Level=1 or Level=2 or Level=3)]]",
          ]
        }]

        performance_counters = [{
          name               = "perf-win"
          streams            = ["Microsoft-Perf"]
          counter_specifiers = ["\\Processor Information(_Total)\\% Processor Time"]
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
          streams      = ["Microsoft-Event", "Microsoft-Perf"]
          destinations = ["law-central"]
        },
      ]
    }

    # A multi-stage transformation (preview): the agent sends only auth messages and anything at
    # warning or worse, and KQL drops cron noise at ingestion. Not associated with the VM, which
    # already sends its syslog through the baseline rule.
    (local.dcr_multi) = {
      kind        = "Linux"
      description = "Syslog filtered on the agent and again at ingestion."

      data_sources = {
        syslogs = [{
          name           = "syslog-filtered"
          streams        = ["Microsoft-Syslog"]
          facility_names = ["*"]
          log_levels     = ["*"]
          transform      = "keep_auth_and_warnings"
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
          streams      = ["Microsoft-Syslog"]
          destinations = ["law-central"]
          transform    = "drop_cron"
        },
      ]

      transformations = {
        "keep_auth_and_warnings" = {
          header_processor = { processor = "header.Syslog" }

          processors = [{
            processor = "filter.Basic"
            # Azure takes the value as a string, even for a numeric column.
            configuration_json = jsonencode({
              any = [
                { all = [{ columnName = "Facility", operator = "==", value = "auth" }] },
                { all = [{ columnName = "SeverityNumber", operator = "<=", value = "4" }] },
              ]
            })
          }]
        }

        "drop_cron" = {
          header_processor = {
            processor          = "header.StandardStream"
            configuration_json = jsonencode({ streamId = "Microsoft-Syslog" })
          }

          processors = [{
            processor          = "transform.KQL"
            configuration_json = jsonencode({ expression = "source | where ProcessName != 'CRON'" })
          }]
        }
      }
    }
  }

  data_collection_rule_associations = {
    # The rule association carries the baseline onto the VM; free-form purpose name.
    "dcra-linux-baseline" = {
      target_resource_id = module.linux_vm.ids[local.vm_name]
      rule               = local.dcr_linux
      description        = "Linux baseline collection for the app VM."
    }

    # The endpoint association name is mandated by Azure: exactly configurationAccessEndpoint.
    "configurationAccessEndpoint" = {
      target_resource_id = module.linux_vm.ids[local.vm_name]
      endpoint           = local.dce_name
      description        = "Configuration access for the app VM's agent."
    }
  }
}
