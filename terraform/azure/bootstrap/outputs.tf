output "backend_config" {
  description = "Contents of ../backend.hcl, used to initialise the main module."
  value       = <<-EOT
    storage_account_name = "${azurerm_storage_account.state.name}"
    container_name       = "${azurerm_storage_container.state.name}"
  EOT
}
