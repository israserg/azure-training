# What the GitHub Actions identity (created in ../foundation) may do on THIS stack's resources.
# Destroyed together with the ACR/AKS they point to; the identity itself survives.

variable "github_ci_enabled" {
  description = "Grant the GitHub CI identity (from ../foundation, apply that first) access to ACR and AKS."
  type        = bool
  default     = true
}

data "azurerm_user_assigned_identity" "github_ci" {
  count               = var.github_ci_enabled ? 1 : 0
  name                = "id-github-ci"
  resource_group_name = "rg-training-ci"
}

# docker push to the registry
resource "azurerm_role_assignment" "github_ci_acr_push" {
  count                = var.github_ci_enabled ? 1 : 0
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPush"
  principal_id         = data.azurerm_user_assigned_identity.github_ci[0].principal_id
}

# `az aks get-credentials` (listClusterUserCredential).
# ⚠️ The cluster uses local accounts (no Entra ID integration), so the kubeconfig this returns has
# cluster-admin rights. Hardening (later exercise): Entra ID integration + Azure RBAC for
# Kubernetes + local_account_disabled = true, then grant "Azure Kubernetes Service RBAC Writer"
# scoped to one namespace instead.
resource "azurerm_role_assignment" "github_ci_aks_user" {
  count                = var.github_ci_enabled ? 1 : 0
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = data.azurerm_user_assigned_identity.github_ci[0].principal_id
}
