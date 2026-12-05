# ---- Control-plane identity ----
# User-assigned (not system-assigned) so we can grant it rights on OUR subnet BEFORE the cluster exists.
# With a custom VNet, AKS needs Network Contributor on the subnet (to manage LB/IPs). `az aks create`
# does this for you; with Terraform it's your job.
resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-${var.aks_name}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_role_assignment" "aks_subnet" {
  scope                = azurerm_subnet.aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "main" {
  name                = var.aks_name
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  dns_prefix          = var.aks_name
  sku_tier            = "Free"
  node_resource_group = "MC_${var.resource_group_name}_${var.aks_name}_${var.location}"
  tags                = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = var.aks_node_size
    node_count                  = 1
    vnet_subnet_id              = azurerm_subnet.aks.id
    temporary_name_for_rotation = "systemtmp" # lets Terraform change vm_size etc. by rotating the pool

    # With NAP the system pool runs only system pods; apps must land on Karpenter nodes.
    only_critical_addons_enabled = var.nap_enabled

    upgrade_settings {
      # Required. Upgrades add 1 extra node temporarily → needs 2 free vCPUs of quota
      # (with the VM running you are at 4/4 → upgrade would fail; set vm_enabled = false first).
      max_surge = "1"
    }
  }

  # Cilium from day one, so enabling NAP later doesn't force cluster re-creation.
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    pod_cidr            = "10.244.0.0/16" # overlay range, must not overlap the VNet
    service_cidr        = "10.0.0.0/16"
    dns_service_ip      = "10.0.0.10"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  # Block is required in azurerm v5 even when NAP is off. Manual = classic node pools only.
  node_provisioning_profile {
    mode               = var.nap_enabled ? "Auto" : "Manual"
    default_node_pools = var.nap_enabled ? "None" : null # NAP: we define our own NodePool (../nap/k8s/nodepool.yaml)
  }

  # Prereqs for Workload Identity (≈ IRSA). Free; used in a later exercise.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  depends_on = [azurerm_role_assignment.aks_subnet]
}

# ---- ACR pull for the kubelet identity (= what --attach-acr did in phase 3) ----
resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                            = azurerm_container_registry.main.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true # identity is brand new; avoids Entra replication race
}
