terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # 2.12.0 is the floor for the moved blocks in moved.tf: azapi has moved state from azurerm
    # resources since 2.1.0, but 2.8.0 to 2.11.x refused those moves on Terraform's resource
    # identity check (azapi GH-1175, fixed in 2.12.0). Its embedded schema knows the default
    # api-versions, so schema_validation_enabled = true works on it; the tests are run against
    # exactly this version to prove it.
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
  }
}
