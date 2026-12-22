<!--
  Header for the complete example README. Edit this file, then regenerate the section between the
  markers with Update-LdoReadmeWithTerraformDocs from this folder (see CONTRIBUTING.md).
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the live-appliable surface: an endpoint plus Linux and Windows rules (syslog, performance
counters, windows event logs, an ingestion-time transform, Log Analytics and platform metrics
destinations, each rule with its default system-assigned identity), a rule with a multi-stage
transformation (filtered on the agent, then by KQL at ingestion), and both association
kinds against a real VM (rule association plus the Azure-mandated configurationAccessEndpoint). It
starts from the azurerm module's complete example. Sources and destinations needing
extra estate (event hubs, monitor accounts, storage, custom streams) live in the mocked tests. The
environment comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e complete`, which applies the stack then always destroys it. The VM and the Log Analytics
ingestion are what it costs.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
