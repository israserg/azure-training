# Long-lived stack (apply once, keep between sessions — like eks-arc/foundation).
# Holds the identity GitHub Actions logs in as. Managed identities are free.
#
# Why not in infra/: infra/ is destroyed every session. A re-created identity gets a new
# client ID, and the GitHub variable AZURE_CLIENT_ID would have to be updated every time.
# Role assignments (what the identity may do) live in infra/ next to the resources they target.

variable "location" {
  type    = string
  default = "swedencentral"
}

variable "github_repo" {
  description = "owner/name of the GitHub repo allowed to log in"
  type        = string
  default     = "israserg/azure-training"
}

variable "github_branch" {
  type    = string
  default = "main"
}

resource "azurerm_resource_group" "ci" {
  name     = "rg-training-ci"
  location = var.location
  tags     = { project = "azure-training", managed_by = "terraform" }
}

resource "azurerm_user_assigned_identity" "github_ci" {
  name                = "id-github-ci"
  location            = azurerm_resource_group.ci.location
  resource_group_name = azurerm_resource_group.ci.name
  tags                = azurerm_resource_group.ci.tags
}

# Trust: "a GitHub OIDC token whose subject is exactly this repo + branch may act as this identity".
# ≈ AWS IAM role trust policy with token.actions.githubusercontent.com:sub condition.
# Subject must match EXACTLY (no wildcards in Entra ID). Other triggers produce other subjects:
#   pull_request            → repo:OWNER/REPO:pull_request
#   job with `environment:` → repo:OWNER/REPO:environment:NAME
resource "azurerm_federated_identity_credential" "github_main" {
  name                      = "github-${replace(var.github_repo, "/", "-")}-${var.github_branch}"
  user_assigned_identity_id = azurerm_user_assigned_identity.github_ci.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "repo:${var.github_repo}:ref:refs/heads/${var.github_branch}"
}

data "azurerm_client_config" "current" {}

# Not secrets — they are identifiers. Store them as GitHub repo *variables*.
output "AZURE_CLIENT_ID" {
  value = azurerm_user_assigned_identity.github_ci.client_id
}

output "AZURE_TENANT_ID" {
  value = data.azurerm_client_config.current.tenant_id
}

output "AZURE_SUBSCRIPTION_ID" {
  value = data.azurerm_client_config.current.subscription_id
}

output "federated_subject" {
  value = azurerm_federated_identity_credential.github_main.subject
}
