# azurerm runs the supporting libre-devops modules (resource group, Log Analytics workspace).
provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs.
  # Microsoft.Insights is for the data collection resources azapi creates: azapi registers none.
  resource_providers_to_register = [
    "Microsoft.Insights",
    "Microsoft.OperationalInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

# azapi creates the data collection endpoint and rule.
provider "azapi" {
  use_oidc = true
}
