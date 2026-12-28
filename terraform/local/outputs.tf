output "urls" {
  value = {
    argocd      = "http://localhost:8080"
    budget_dev  = "http://localhost:8081"
    budget_prod = "http://localhost:8082"
    grafana     = "http://localhost:8083"
  }
}

output "grafana_password" {
  value     = random_password.grafana.result
  sensitive = true
}
