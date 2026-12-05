# Auth: the provider reuses your `az login` session locally (CI will use OIDC later).
# Subscription: from ARM_SUBSCRIPTION_ID (exported by env.sh).
provider "azurerm" {
  features {}
}
