terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "azurerm" {
  }
}

provider "azurerm" {
  features {}
  resource_providers_to_register = [
    "Microsoft.Web",
    "Microsoft.Network",
    "Microsoft.OperationalInsights",
    "Microsoft.Insights",
  ]
}