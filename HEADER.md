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

Azure Monitor data collection endpoints, rules, and associations through azapi: the same inputs and
outputs as [terraform-azurerm-data-collection](https://github.com/libre-devops/terraform-azurerm-data-collection),
plus a managed identity on every endpoint, which azurerm cannot set.

[![CI](https://github.com/libre-devops/terraform-azapi-data-collection/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-data-collection/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-data-collection?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-data-collection/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-data-collection)](./LICENSE)

---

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

Every input and output of the azurerm module is here with the same name, type, default and
validation, so a caller switches by changing `source` (see
[Moving from terraform-azurerm-data-collection](#moving-from-terraform-azurerm-data-collection)).
The azapi provider needs configuring in the root module, with the same authentication as azurerm
(for example `provider "azapi" { use_oidc = true }`).

## Network security perimeter

Set `secured_by_perimeter = true` on an individual endpoint to send
`SecuredByPerimeter` to Azure. Configure its perimeter association and access rules
separately. This setting takes precedence over `public_network_access_enabled`.
By default the existing boolean still selects `Enabled` or `Disabled`. To opt out
and keep public access off, set both flags to `false`.

## Why azapi

Libre DevOps keeps an azapi module beside an azurerm one when azurerm lags the Azure API for a
resource. Here the gap is the data collection endpoint's managed identity:

- A network security perimeter needs a managed identity on the resources it holds ("Managed
  identity needs to be assigned on resources for perimeter access", Microsoft Learn).
- ARM takes `identity` on `Microsoft.Insights/dataCollectionEndpoints` (the 2023-03-11 REST spec
  has it, as did 2022-06-01).
- azurerm 5.16.0's `azurerm_monitor_data_collection_endpoint` has no `identity` block.

This module drives all three data collection resource types through `azapi_resource`, maps the
azurerm module's inputs onto the ARM bodies, and adds the endpoint identity.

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
- **Composition-ready outputs**: ids, zipmaps, immutable ids (the `DCR-...` identifier agents
  and the ingestion API use), rule identities, endpoint principal ids, and the endpoint's
  ingestion and configuration access URLs.

## Endpoint identity

Every endpoint gets a system-assigned managed identity unless its `identity` says otherwise:

| `identity` | Sent to ARM | `data_collection_endpoint_principal_ids` |
|---|---|---|
| unset (the default) | `SystemAssigned` | the system identity's principal id |
| `{ type = "None" }` | `None`, which removes an identity the endpoint has | `null` |
| `{ type = "UserAssigned", identity_ids = [...] }` | `UserAssigned` with the ids | `null` |
| `{ type = "SystemAssigned, UserAssigned", identity_ids = [...] }` | both | the system identity's principal id |

`identity_ids` is required for the user-assigned types and refused for `None` and `SystemAssigned`.
The input has the same shape and validation as the app identity in
terraform-azurerm-logic-app-standard. Rules keep the azurerm module's `identity` input unchanged: a
rule without it is sent as identity type `None`, as azurerm sends it.

## How the inputs map to the ARM body

The bodies follow the 2023-03-11 REST spec (`dataCollectionEndpoints_API.json`,
`dataCollectionRules_API.json` and `dataCollectionRuleAssociations_API.json` in
Azure/azure-rest-api-specs) and the way azurerm 5.16.0 builds the same requests. Anything left
unset or empty is written as `null`, and `ignore_null_property` keeps it out of the request. azurerm
leaves out the same lists and objects, but sends an unset description as an empty string.

| Input | ARM property |
|---|---|
| endpoint `kind`, `description` | `kind`, `properties.description` |
| endpoint `public_network_access_enabled` | `properties.networkAcls.publicNetworkAccess`: `Enabled` or `Disabled` |
| endpoint `identity` | `identity` (azapi's `identity` block) |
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
- **`SecuredByPerimeter` is not reachable.** ARM's `publicNetworkAccess` also takes
  `SecuredByPerimeter`; the azurerm interface's boolean gives `Enabled` or `Disabled` only.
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
   only: each endpoint gains its system-assigned identity, and the bodies are written at the
   module's api-version. A caller moving from azurerm module 5.1.0 or later also sees
   `module.data_collection.azapi_update_resource.data_collection_endpoint_identity["..."]` listed
   as removed from state. Where present, `azapi_update_resource.endpoint_network_access`
   is also removed from state. The endpoint manages both settings directly. The two
   `removed` blocks in `moved.tf` leave the endpoint intact. If any line says "must be
   replaced" or "will be destroyed", stop and do not apply.
4. Apply. A second plan should show no changes.

To switch an endpoint without giving it an identity, set `identity = { type = "None" }` on it in
the same change.

How this was checked: `tests/moved_from_azurerm.tftest.hcl` applies a caller of the published
azurerm module (5.0.1) with mocked providers, changes its source to this module on the same state,
and checks that every endpoint, rule and association keeps its id; without the moved blocks the same
test fails. A mock does not run azapi's own plan, and the move has not been run against Azure yet,
which is why step 3 reads the plan before applying.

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

Both are the azurerm module's examples with the source changed.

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
