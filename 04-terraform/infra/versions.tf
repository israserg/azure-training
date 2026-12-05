terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # Partial configuration: values come from backend.hcl  (terraform init -backend-config=backend.hcl)
  backend "azurerm" {}
}
