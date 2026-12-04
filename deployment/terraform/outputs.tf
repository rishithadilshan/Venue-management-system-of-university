output "resource_group_name" {
  description = "Azure resource group name"
  value       = data.azurerm_resource_group.uvms.name
}

output "vm_name" {
  description = "Azure virtual machine name"
  value       = azurerm_linux_virtual_machine.uvms.name
}

output "public_ip" {
  description = "Azure VM public IP address"
  value       = azurerm_public_ip.uvms.ip_address
}

output "app_url" {
  description = "URL of the deployed application"
  value       = "http://${azurerm_public_ip.uvms.ip_address}:8080/"
}

output "ssh_command" {
  description = "SSH command to connect to the Azure VM"
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.uvms.ip_address}"
}