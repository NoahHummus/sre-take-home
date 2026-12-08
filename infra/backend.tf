terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # State lives in the azure storage account/container provisioned by bootstrap-tfstate.sh. 
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "webapp.tfstate" # the blob name inside the container
    use_azuread_auth = true             # the storage account has keys disabled
  }
}

provider "azurerm" {
  features {}

  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"

}