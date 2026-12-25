# Terraform settings: the providers this project needs, their allowed versions,
# and the azurerm backend that keeps state in an Azure Storage account.
# The backend block is empty, so its settings are supplied at 'terraform init'.
# Docs: https://developer.hashicorp.com/terraform/language/block/terraform
# Docs: https://developer.hashicorp.com/terraform/language/backend/azurerm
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

# AzureRM provider configuration. 'features {}' is required, and the listed
# Azure resource providers are registered on the subscription.
# Docs: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs
provider "azurerm" {
  features {}
  resource_providers_to_register = [
    "Microsoft.Web",
    "Microsoft.Network",
    "Microsoft.OperationalInsights",
    "Microsoft.Insights",
  ]
}