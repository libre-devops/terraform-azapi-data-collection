# azurerm runs the supporting libre-devops modules (resource group, Log Analytics workspace,
# network, Linux VM).
provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs.
  # Microsoft.Insights is for the data collection resources azapi creates: azapi registers none.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.Insights",
    "Microsoft.Network",
    "Microsoft.OperationalInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

# azapi creates the data collection endpoint, rules and associations.
provider "azapi" {
  use_oidc = true
}
