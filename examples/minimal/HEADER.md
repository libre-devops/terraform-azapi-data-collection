<!--
  Header for the minimal example README. Edit this file, then regenerate the section between the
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

# Minimal example

The smallest valid call to this module: one endpoint and one Linux rule shipping syslog and core
performance counters to Log Analytics. It is the azurerm module's minimal example with the source
changed, and the endpoint gets a system-assigned identity by default. The open_endpoints_are_visible
check will point out the endpoint's public network access on purpose (an AMPLS earns the private
posture). The environment comes from the Terraform workspace (`terraform.workspace`), not a
variable. Run it with `just e2e minimal`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
