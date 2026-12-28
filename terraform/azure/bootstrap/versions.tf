terraform {
  required_version = "~> 1.17"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.16.0"
    }
  }
}

provider "azurerm" {
  features {}

  # The storage account has shared keys turned off.
  storage_use_azuread = true

  # azurerm 5 registers no resource providers unless told to.
  resource_providers_to_register = ["Microsoft.Consumption", "Microsoft.Storage"]
}
