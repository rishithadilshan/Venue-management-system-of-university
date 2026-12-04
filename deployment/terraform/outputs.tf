output "vm_id" {
  description = "Azure Linux VM resource ID"
  value       = azurerm_linux_virtual_machine.uvms.id
}

output "public_ip" {
  description = "Azure VM public IP address"
  value       = azurerm_public_ip.uvms.ip_address
}

output "app_url" {
  description = "URL of the deployed application"
  value       = "http://${azurerm_public_ip.uvms.ip_address}/"
}

output "ssh_command" {
  description = "SSH command for connecting to the Azure VM (from an allowed IP)"
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.uvms.ip_address}"
}
