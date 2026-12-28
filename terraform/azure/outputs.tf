output "resource_group_name" {
  description = "Resource group of the cluster."
  value       = azurerm_resource_group.this.name
}

output "node_resource_group_name" {
  description = "Resource group AKS creates for nodes, disks and the load balancer. It must be gone after a destroy."
  value       = azurerm_kubernetes_cluster.this.node_resource_group
}

output "cluster_name" {
  description = "Name of the AKS cluster."
  value       = azurerm_kubernetes_cluster.this.name
}

output "oidc_issuer_url" {
  description = "Issuer URL for workload identity federated credentials."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "get_credentials_command" {
  description = "Command that points kubectl at the cluster."
  value       = "az aks get-credentials --resource-group ${azurerm_resource_group.this.name} --name ${azurerm_kubernetes_cluster.this.name} && kubelogin convert-kubeconfig -l azurecli"
}

output "grafana_password" {
  description = "Password of the Grafana admin user."
  value       = random_password.grafana.result
  sensitive   = true
}
