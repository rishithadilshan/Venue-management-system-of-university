terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # Partial backend configuration: the storage account, container and key are
  # passed with -backend-config by the Jenkins pipeline (see deployment/README.md).
  backend "azurerm" {}
}
