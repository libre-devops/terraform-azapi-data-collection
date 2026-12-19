<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Data Collection (azapi)

Azure Monitor data collection endpoints, rules, and associations through azapi, with the inputs and
outputs of [terraform-azurerm-data-collection](https://github.com/libre-devops/terraform-azurerm-data-collection)
and a system-assigned identity on every rule by default.

[![CI](https://github.com/libre-devops/terraform-azapi-data-collection/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-data-collection/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-data-collection?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-data-collection/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-data-collection)](./LICENSE)

---

> **Retired.** Use [terraform-azurerm-data-collection](https://github.com/libre-devops/terraform-azurerm-data-collection)
> for new work. This module was built to give a data collection endpoint a managed identity, and
> ARM accepts none on that resource type. The azurerm module covers the rest: a system-assigned
> identity on every rule by default, and `SecuredByPerimeter` on an endpoint. 5.1.0 is the last
> release and the repository is archived. One thing only this module does: a rule with both a
> system-assigned and a user-assigned identity, which azurerm does not accept.

## Overview

Data collection rules are how everything reaches Azure Monitor now (the agent, custom logs, the
ingestion API, Prometheus), and the raw resource is a deep nest of blocks that most callers get
wrong somewhere between streams, destinations, and flows. The module keeps the full surface but
holds the invariants:

- **The whole DCR surface, typed**: all ten data source kinds (syslog, performance counters,
  windows event logs, extensions, log files, IIS logs, Prometheus forwarding, platform
  telemetry, firewall logs, event hub import), all eight destination kinds (Log Analytics,
  Azure Monitor metrics, monitor accounts, event hubs, storage blob and table variants), data
  flows with ingestion-time `transform_kql`, and custom stream declarations keyed by stream
  name.
- **Invariants held at plan time**: every rule needs at least one destination and one data
  flow; endpoint references are by in-module key or external id, never both; sampling
  frequencies stay in Azure's 1 to 1800 second window; kinds are validated. azapi then checks
  every body against the ARM schema embedded in the provider.
- **Associations follow the pass-ids principle**: bind a rule or an endpoint to any target
  resource id, exactly one per association, and the Azure rule that an endpoint association
  must be named `configurationAccessEndpoint` is enforced before ARM would refuse it.
- **The endpoint story is honest**: `check` blocks surface every endpoint left on public
  network access (the workable default until an AMPLS fronts it) and every rule whose sources
  ingest through an endpoint it does not have.
- **A managed identity on every rule**: system-assigned unless the rule's `identity` says
  otherwise (see [Identity](#identity)).
- **Composition-ready outputs**: ids, zipmaps, immutable ids (the `DCR-...` identifier agents
  and the ingestion API use), rule identities, and the endpoint's ingestion and configuration
  access URLs.

## Usage

```hcl
module "data_collection" {
  source  = "libre-devops/data-collection/azapi"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  data_collection_endpoints = {
    (local.dce_name) = {
      public_network_access_enabled = false
    }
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
      }

      destinations = {
        log_analytics = [{
          name                  = "law-central"
          workspace_resource_id = module.log_analytics.workspace_ids[local.law_name]
        }]
      }

      data_flows = [{ streams = ["Microsoft-Syslog"], destinations = ["law-central"] }]
    }
  }

  data_collection_rule_associations = {
    "dcra-linux-baseline" = {
      target_resource_id = module.linux_vm.ids[local.vm_name]
      rule               = local.dcr_name
    }
  }
}
```

The inputs and outputs have the azurerm module's names and types, so a caller switches by changing
`source` (see
[Moving from terraform-azurerm-data-collection](#moving-from-terraform-azurerm-data-collection)).
Two things differ: a rule is system-assigned unless its `identity` says otherwise, and an endpoint
takes no identity.
The azapi provider needs configuring in the root module, with the same authentication as azurerm
(for example `provider "azapi" { use_oidc = true }`).

## Network security perimeter

Set `secured_by_perimeter = true` on an individual endpoint to send
`SecuredByPerimeter` to Azure. Configure its perimeter association and access rules
separately. This setting takes precedence over `public_network_access_enabled`.
By default the existing boolean still selects `Enabled` or `Disabled`. To opt out
and keep public access off, set both flags to `false`.

## Identity

Every rule gets a system-assigned managed identity unless its `identity` says otherwise:

| `identity` | Sent to ARM | `data_collection_rule_identities` |
|---|---|---|
| unset (the default) | `SystemAssigned` | the system identity's principal and tenant ids |
| `{ type = "None" }` | `None`, which removes an identity the rule has | no entry for the rule |
| `{ type = "UserAssigned", identity_ids = [...] }` | `UserAssigned` with the ids | a null principal id |
| `{ type = "SystemAssigned, UserAssigned", identity_ids = [...] }` | both | the system identity's principal and tenant ids |

`identity_ids` is required for the user-assigned types and refused for `None` and `SystemAssigned`.
The module assigns no roles: an identity can do nothing until it is granted a role.

An endpoint has no identity and no `identity` input: ARM accepts no managed identity on
`Microsoft.Insights/dataCollectionEndpoints` (the only type it takes is `None`).

## How the inputs map to the ARM body

The bodies follow the 2023-03-11 REST spec (`dataCollectionEndpoints_API.json`,
`dataCollectionRules_API.json` and `dataCollectionRuleAssociations_API.json` in
Azure/azure-rest-api-specs) and the way azurerm 5.16.0 builds the same requests. Anything left
unset or empty is written as `null`, and `ignore_null_property` keeps it out of the request. azurerm
leaves out the same lists and objects, but sends an unset description as an empty string.

| Input | ARM property |
|---|---|
| endpoint `kind`, `description` | `kind`, `properties.description` |
| endpoint `public_network_access_enabled`, `secured_by_perimeter` | `properties.networkAcls.publicNetworkAccess`: `Enabled`, `Disabled` or `SecuredByPerimeter` |
| rule `kind`, `description`, `identity` | `kind`, `properties.description`, `identity` |
| rule `data_collection_endpoint` or `_id` | `properties.dataCollectionEndpointId` |
| `stream_declarations` | `properties.streamDeclarations`, keyed by stream name |
| `data_import.event_hub_data_sources` | `dataSources.dataImports.eventHub` (one object) |
| `extensions` | `dataSources.extensions`; `extension_json` is decoded into `extensionSettings` |
| `iis_logs`, `log_files` | `dataSources.iisLogs`, `dataSources.logFiles` |
| `performance_counters`, `platform_telemetries` | `dataSources.performanceCounters`, `dataSources.platformTelemetry` |
| `prometheus_forwarders` | `dataSources.prometheusForwarder`; `label_include_filters` becomes the `labelIncludeFilter` map |
| `syslogs`, `windows_event_logs`, `windows_firewall_logs` | `dataSources.syslog`, `dataSources.windowsEventLogs`, `dataSources.windowsFirewallLogs` |
| `azure_monitor_metrics` | `destinations.azureMonitorMetrics` |
| `event_hub`, `event_hub_direct` | `destinations.eventHubs`, `destinations.eventHubsDirect` (arrays of one) |
| `log_analytics`, `monitor_accounts` | `destinations.logAnalytics`, `destinations.monitoringAccounts` |
| `storage_blobs`, `storage_blobs_direct`, `storage_tables_direct` | `destinations.storageAccounts`, `destinations.storageBlobsDirect`, `destinations.storageTablesDirect` |
| `data_flows` | `properties.dataFlows` |
| association `rule` or `rule_id`, `endpoint` or `endpoint_id`, `description` | `properties.dataCollectionRuleId`, `properties.dataCollectionEndpointId`, `properties.description`, under the target resource |

Where it is not one to one:

- **One event hub data source.** ARM's `dataImports.eventHub` is a single object. azurerm sends the
  first entry of `event_hub_data_sources` and drops the rest without a word; this module refuses a
  list that does not hold exactly one entry.
- **`SecuredByPerimeter` has its own flag.** `secured_by_perimeter = true` sends
  `SecuredByPerimeter` and takes precedence over `public_network_access_enabled`.
- **A rule's identity.** A rule without `identity` gets a system-assigned identity, and
  `identity = { type = "None" }` is sent as identity type `None`. `identity.type` is required when
  `identity` is set.
- **ARM properties azurerm 5 does not model** are not inputs here either: `agentSettings`,
  `references` (enrichment data), a data source's own `transformKql`, a firewall log's
  `profileFilter`, a flow's `captureOverflow`, and the `microsoftFabric` and `azureDataExplorer`
  destinations.
- **A rule's kind change is an update.** azurerm replaces a rule whose `kind` changes from one value
  to another. A new rule has a new immutable id, so this module never replaces a rule on its own; if
  ARM refuses the change, replace the rule on purpose with `terraform apply -replace`.
- **Plan-time checks move.** azurerm's provider validated values such as source name lengths and the
  Prometheus label at plan. Here azapi's schema validation checks property names and the enums the
  spec closes; anything else is checked by ARM at apply.
- **`resource_group_id` is validated** as a resource group id, since it is used as the parent id
  directly rather than parsed.

## API versions and schema validation

Each resource type has its own api-version input, so it can be moved from the root module without a
release of this module:

| Input | Type | Default |
|---|---|---|
| `data_collection_endpoint_api_version` | `Microsoft.Insights/dataCollectionEndpoints` | `2023-03-11` |
| `data_collection_rule_api_version` | `Microsoft.Insights/dataCollectionRules` | `2023-03-11` |
| `data_collection_rule_association_api_version` | `Microsoft.Insights/dataCollectionRuleAssociations` | `2023-03-11` |

2023-03-11 is the oldest version Microsoft Learn lists for a data collection endpoint in a network
security perimeter, and the version azurerm 5 uses for all three types. `schema_validation_enabled`
(default `true`) checks every body against the schema embedded in the azapi provider at plan. azapi
refuses an api-version its embedded schema does not know, so set it to `false` to use a newer
version than the installed azapi knows, or upgrade azapi.

The azapi floor is 2.12.0, for the moved blocks below: azapi 2.8.0 to 2.11.x refused moves from
azurerm on Terraform's resource identity check (azapi GH-1175, fixed in 2.12.0). The tests pass on
exactly 2.12.0 with schema validation on.

## Upgrading from 5.0.x to 5.1.0

Two identity changes. Neither replaces a resource.

**Rules get a system-assigned identity.** A rule that does not set `identity` now gets a
system-assigned managed identity, added in place on the next apply. To keep a rule without one,
set `identity = { type = "None" }` on it. `identity.type` is now required when `identity` is set,
so replace `identity = {}` with nothing (unset is system-assigned). 5.1.0 also checks at plan time
that `identity.type` is `None`, `SystemAssigned`, `UserAssigned` or
`"SystemAssigned, UserAssigned"`, and that `identity_ids` is set for the user-assigned types and
for no other.

**Endpoints take no identity.** ARM accepts no managed identity on a data collection endpoint, so
5.0.0's default, a system-assigned identity on every endpoint, could not be created. 5.1.0 sends no
identity on an endpoint and drops the endpoint `identity` input and the
`data_collection_endpoint_principal_ids` output. An `identity` left on an endpoint is ignored and
can be deleted; remove any reference to `data_collection_endpoint_principal_ids`.

5.1.0 also adds `secured_by_perimeter` on each endpoint (default `false`).

## Moving from terraform-azurerm-data-collection

Switch a caller by changing the module block's source. Nothing is destroyed or recreated: the module
carries `moved` blocks from the azurerm module's resource addresses to its own, and azapi turns each
azurerm instance into an `azapi_resource` in state. A rule keeps its immutable id, which callers
have baked into ingestion URLs and agent configuration.

1. Change the module block, keeping its name (here `data_collection`) and its inputs:

   ```hcl
   module "data_collection" {
     source  = "libre-devops/data-collection/azapi"
     version = "~> 5.0"

     # inputs unchanged
   }
   ```

2. Add azapi to `required_providers` (`>= 2.12.0, < 3.0.0`) and configure it as you configure
   azurerm, for example `provider "azapi" { use_oidc = true }`. Keep azurerm for your other
   modules; the move itself does not need it.
3. Run `terraform init -upgrade`, then `terraform plan`. The plan lists each instance as moved
   (`module.data_collection.azurerm_monitor_data_collection_rule.this["..."]` has moved to
   `module.data_collection.azapi_resource.data_collection_rule["..."]`) and shows updates in place
   only: each rule without an identity gains a system-assigned one, and the bodies are written at
   the module's api-version. A caller moving from azurerm module 5.1.0 or later also sees
   `module.data_collection.azapi_update_resource.data_collection_endpoint_identity["..."]` listed
   as removed from state. Where present, `azapi_update_resource.endpoint_network_access`
   is also removed from state. The endpoint manages both settings directly. The two
   `removed` blocks in `moved.tf` leave the endpoint intact. If any line says "must be
   replaced" or "will be destroyed", stop and do not apply.
4. Apply. A second plan should show no changes.

To switch a rule without giving it an identity, set `identity = { type = "None" }` on it in the
same change. A rule that sets `identity = {}` needs the line removed (unset is system-assigned) or a
`type`. An `identity` on an endpoint is ignored.

`tests/moved_from_azurerm.tftest.hcl` checks the move with mocked providers: every endpoint, rule
and association keeps its id. A mock does not run azapi's own plan, so read the first plan after the
switch before applying, as step 3 says.

If a move is ever refused (for example an azapi older than 2.12.0 held in the lock file, which
`terraform init -upgrade` moves on), the manual route is to take each azurerm address out of state
with `terraform state rm` and import it with an `import` block, for example:

```hcl
import {
  to = module.data_collection.azapi_resource.data_collection_rule["dcr-ldo-uks-prd-001"]
  id = "/subscriptions/<subscription id>/resourceGroups/<resource group>/providers/Microsoft.Insights/dataCollectionRules/dcr-ldo-uks-prd-001?api-version=2023-03-11"
}
```

Endpoints import the same way, and an association's id is the target resource id followed by
`/providers/Microsoft.Insights/dataCollectionRuleAssociations/<name>`.

## Cost

Data collection endpoints, rules and associations have no meter of their own. Ingestion is billed by
the destination (Log Analytics, Azure Monitor metrics, storage, event hubs). In the examples that
is Log Analytics ingestion, and the complete example also runs a small VM.

## Examples

- [`examples/minimal`](./examples/minimal): one endpoint and one Linux rule shipping syslog and
  core performance counters to Log Analytics.
- [`examples/complete`](./examples/complete): an endpoint, Linux and Windows rules with transforms,
  managed identity and platform metrics, and both association kinds against a real VM.

Both follow the azurerm module's examples.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, and `just docs` (the
plan/apply/destroy recipes mirror the action, including the storage firewall dance; `just e2e`
applies an example then always destroys it, defaulting to `minimal`, so nothing is left running).
Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.12.0, < 3.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.data_collection_endpoint](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.data_collection_rule](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.data_collection_rule_association](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_data_collection_endpoint_api_version"></a> [data\_collection\_endpoint\_api\_version](#input\_data\_collection\_endpoint\_api\_version) | api-version for Microsoft.Insights/dataCollectionEndpoints. Defaults to 2023-03-11, the oldest version Microsoft Learn lists for a data collection endpoint in a network security perimeter, and the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema\_validation\_enabled = false or a newer azapi. | `string` | `"2023-03-11"` | no |
| <a name="input_data_collection_endpoints"></a> [data\_collection\_endpoints](#input\_data\_collection\_endpoints) | Map of data collection endpoints keyed by name (dce-...). Endpoints front the ingestion and<br/>configuration access paths for data collection rules: rules that use stream declarations,<br/>log files, IIS logs, or Prometheus forwarding need one, and AMPLS private ingestion scopes<br/>one. public\_network\_access\_enabled defaults to true because a private endpoint only works<br/>once an AMPLS (monitor-private-link-scope module) fronts it; flip it off when that plumbing<br/>exists. An endpoint has no managed identity: ARM accepts none on<br/>Microsoft.Insights/dataCollectionEndpoints.<br/><br/>Set secured\_by\_perimeter = true to select SecuredByPerimeter for this endpoint.<br/>It takes precedence over public\_network\_access\_enabled. Manage the perimeter association<br/>separately. The default is false. | <pre>map(object({<br/>    kind                          = optional(string)<br/>    description                   = optional(string)<br/>    public_network_access_enabled = optional(bool, true)<br/>    secured_by_perimeter          = optional(bool, false)<br/>  }))</pre> | `{}` | no |
| <a name="input_data_collection_rule_api_version"></a> [data\_collection\_rule\_api\_version](#input\_data\_collection\_rule\_api\_version) | api-version for Microsoft.Insights/dataCollectionRules. Defaults to 2023-03-11, the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema\_validation\_enabled = false or a newer azapi. | `string` | `"2023-03-11"` | no |
| <a name="input_data_collection_rule_association_api_version"></a> [data\_collection\_rule\_association\_api\_version](#input\_data\_collection\_rule\_association\_api\_version) | api-version for Microsoft.Insights/dataCollectionRuleAssociations. Defaults to 2023-03-11, the version azurerm 5 uses for the same resource. Bump it from the root module; a version newer than the installed azapi's embedded schema needs schema\_validation\_enabled = false or a newer azapi. | `string` | `"2023-03-11"` | no |
| <a name="input_data_collection_rule_associations"></a> [data\_collection\_rule\_associations](#input\_data\_collection\_rule\_associations) | Map of associations keyed by association name, binding a target resource (VM, VMSS, AKS<br/>node pool, Arc machine) to a rule or an endpoint. target\_resource\_id follows the pass-ids<br/>principle. Reference an in-module rule or endpoint by map key (rule / endpoint) or an<br/>external one by id (rule\_id / endpoint\_id); exactly one of the four per association. Azure<br/>requires an endpoint association to be named configurationAccessEndpoint, one per target. | <pre>map(object({<br/>    target_resource_id = string<br/><br/>    rule        = optional(string)<br/>    rule_id     = optional(string)<br/>    endpoint    = optional(string)<br/>    endpoint_id = optional(string)<br/><br/>    description = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_data_collection_rules"></a> [data\_collection\_rules](#input\_data\_collection\_rules) | Map of data collection rules keyed by name (dcr-...). The full typed surface: data\_sources<br/>(all ten kinds), destinations (all eight kinds), data\_flows with optional KQL transforms,<br/>and stream\_declarations keyed by stream name for custom text or JSON streams. Reference an<br/>in-module endpoint by map key (data\_collection\_endpoint) or an external one by id<br/>(data\_collection\_endpoint\_id). CUSTOM TABLE PREREQUISITE: a flow whose output stream is<br/>Custom-<Table>\_CL needs that custom table to already exist in the destination workspace or<br/>ARM refuses the rule (InvalidPayload, table not available). The Libre DevOps<br/>log-analytics-workspace module creates custom tables natively (custom\_tables, via<br/>azurerm\_log\_analytics\_workspace\_table\_custom\_log); reference its custom\_table\_ids so the<br/>table lands before the rule. ARM takes one event hub under data\_import, so<br/>event\_hub\_data\_sources holds exactly one entry. identity: leave it unset for a<br/>system-assigned managed identity; { type = "None" } gives the rule no identity; UserAssigned<br/>or "SystemAssigned, UserAssigned" take identity\_ids. | <pre>map(object({<br/>    kind        = optional(string)<br/>    description = optional(string)<br/><br/>    data_collection_endpoint    = optional(string)<br/>    data_collection_endpoint_id = optional(string)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    stream_declarations = optional(map(object({<br/>      columns = list(object({<br/>        name = string<br/>        type = string<br/>      }))<br/>    })), {})<br/><br/>    data_sources = optional(object({<br/>      data_import = optional(object({<br/>        event_hub_data_sources = list(object({<br/>          name           = string<br/>          stream         = string<br/>          consumer_group = optional(string)<br/>        }))<br/>      }))<br/><br/>      extensions = optional(list(object({<br/>        name               = string<br/>        extension_name     = string<br/>        streams            = list(string)<br/>        extension_json     = optional(string)<br/>        input_data_sources = optional(list(string))<br/>      })), [])<br/><br/>      iis_logs = optional(list(object({<br/>        name            = string<br/>        streams         = list(string)<br/>        log_directories = optional(list(string))<br/>      })), [])<br/><br/>      log_files = optional(list(object({<br/>        name          = string<br/>        streams       = list(string)<br/>        file_patterns = list(string)<br/>        format        = optional(string, "text")<br/><br/>        settings = optional(object({<br/>          text = object({<br/>            record_start_timestamp_format = string<br/>          })<br/>        }))<br/>      })), [])<br/><br/>      performance_counters = optional(list(object({<br/>        name                          = string<br/>        streams                       = list(string)<br/>        counter_specifiers            = list(string)<br/>        sampling_frequency_in_seconds = optional(number, 60)<br/>      })), [])<br/><br/>      platform_telemetries = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/>      })), [])<br/><br/>      prometheus_forwarders = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/><br/>        label_include_filters = optional(list(object({<br/>          label = string<br/>          value = string<br/>        })), [])<br/>      })), [])<br/><br/>      syslogs = optional(list(object({<br/>        name           = string<br/>        streams        = list(string)<br/>        facility_names = list(string)<br/>        log_levels     = list(string)<br/>      })), [])<br/><br/>      windows_event_logs = optional(list(object({<br/>        name           = string<br/>        streams        = list(string)<br/>        x_path_queries = list(string)<br/>      })), [])<br/><br/>      windows_firewall_logs = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/>      })), [])<br/>    }))<br/><br/>    destinations = object({<br/>      azure_monitor_metrics = optional(object({<br/>        name = string<br/>      }))<br/><br/>      event_hub = optional(object({<br/>        name         = string<br/>        event_hub_id = string<br/>      }))<br/><br/>      event_hub_direct = optional(object({<br/>        name         = string<br/>        event_hub_id = string<br/>      }))<br/><br/>      log_analytics = optional(list(object({<br/>        name                  = string<br/>        workspace_resource_id = string<br/>      })), [])<br/><br/>      monitor_accounts = optional(list(object({<br/>        name               = string<br/>        monitor_account_id = string<br/>      })), [])<br/><br/>      storage_blobs = optional(list(object({<br/>        name               = string<br/>        storage_account_id = string<br/>        container_name     = string<br/>      })), [])<br/><br/>      storage_blobs_direct = optional(list(object({<br/>        name               = string<br/>        storage_account_id = string<br/>        container_name     = string<br/>      })), [])<br/><br/>      storage_tables_direct = optional(list(object({<br/>        name               = string<br/>        storage_account_id = string<br/>        table_name         = string<br/>      })), [])<br/>    })<br/><br/>    data_flows = list(object({<br/>      streams      = list(string)<br/>      destinations = list(string)<br/><br/>      built_in_transform = optional(string)<br/>      output_stream      = optional(string)<br/>      transform_kql      = optional(string)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the data collection resources. | `string` | n/a | yes |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Id of the resource group to deploy into, used as the parent id of the endpoints and rules (pass the rg module's ids output). | `string` | n/a | yes |
| <a name="input_schema_validation_enabled"></a> [schema\_validation\_enabled](#input\_schema\_validation\_enabled) | Validate every request body against the schema embedded in the azapi provider at plan. On by default: azapi's schema knows the default api-versions of all three types. Set it to false to use an api-version newer than the installed azapi knows, which azapi otherwise refuses at plan. | `bool` | `true` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to the endpoints and rules (associations are extension resources and carry no tags). | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_data_collection_endpoint_ids"></a> [data\_collection\_endpoint\_ids](#output\_data\_collection\_endpoint\_ids) | Map of data collection endpoint name to its id. |
| <a name="output_data_collection_endpoint_ids_zipmap"></a> [data\_collection\_endpoint\_ids\_zipmap](#output\_data\_collection\_endpoint\_ids\_zipmap) | Map of data collection endpoint name to {name, id} for easy composition. |
| <a name="output_data_collection_endpoints"></a> [data\_collection\_endpoints](#output\_data\_collection\_endpoints) | Map of endpoint name to its useful attributes: id, immutable id, and the configuration access, logs ingestion, and metrics ingestion endpoints. |
| <a name="output_data_collection_rule_association_ids"></a> [data\_collection\_rule\_association\_ids](#output\_data\_collection\_rule\_association\_ids) | Map of association name to its id. |
| <a name="output_data_collection_rule_identities"></a> [data\_collection\_rule\_identities](#output\_data\_collection\_rule\_identities) | Map of rule name to its managed identity principal and tenant ids, for rules that have an identity (every rule unless its identity is { type = "None" }). The principal id is null for a UserAssigned-only identity. |
| <a name="output_data_collection_rule_ids"></a> [data\_collection\_rule\_ids](#output\_data\_collection\_rule\_ids) | Map of data collection rule name to its id. |
| <a name="output_data_collection_rule_ids_zipmap"></a> [data\_collection\_rule\_ids\_zipmap](#output\_data\_collection\_rule\_ids\_zipmap) | Map of data collection rule name to {name, id} for easy composition. |
| <a name="output_data_collection_rule_immutable_ids"></a> [data\_collection\_rule\_immutable\_ids](#output\_data\_collection\_rule\_immutable\_ids) | Map of rule name to its immutable id (the DCR-... identifier agents and ingestion APIs use). |
<!-- END_TF_DOCS -->
