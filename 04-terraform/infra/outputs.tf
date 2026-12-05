output "vm_public_ip" {
  value = var.vm_enabled ? azurerm_public_ip.vm[0].ip_address : null
}

output "vm_ssh" {
  value = var.vm_enabled ? "ssh azureuser@${azurerm_public_ip.vm[0].ip_address}" : null
}

output "acr_login_server" {
  value = azurerm_container_registry.main.login_server
}

output "aks_get_credentials" {
  value = "az aks get-credentials -g ${azurerm_resource_group.main.name} -n ${azurerm_kubernetes_cluster.main.name} --overwrite-existing"
}

output "aks_node_resource_group" {
  value = azurerm_kubernetes_cluster.main.node_resource_group
}

output "aks_kubelet_identity_object_id" {
  value = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}

output "aks_oidc_issuer_url" {
  value = azurerm_kubernetes_cluster.main.oidc_issuer_url
}
