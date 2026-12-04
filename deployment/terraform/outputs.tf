# Azure VM Public IP
output "public_ip" {
  description = "Public IP address of the UVMS server"
  value       = azurerm_public_ip.uvms.ip_address
}

# Azure VM Name
output "vm_name" {
  description = "Name of the Azure Virtual Machine"
  value       = azurerm_linux_virtual_machine.uvms.name
}

# Azure Admin Username
output "admin_username" {
  description = "Linux administrator username"
  value       = azurerm_linux_virtual_machine.uvms.admin_username
}

# Azure Resource Group
output "resource_group_name" {
  description = "Name of the Azure Resource Group"
  value       = azurerm_resource_group.uvms.name
}
