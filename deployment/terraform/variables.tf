variable "subscription_id" {
  description = "Azure subscription ID"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "India South Central"
}

variable "resource_group_name" {
  description = "Azure resource group name"
  type        = string
  default     = "uvms-resource-group"
}

variable "vm_name" {
  description = "Azure virtual machine name"
  type        = string
  default     = "uvms-server"
}

variable "admin_username" {
  description = "Linux administrator username"
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key" {
  description = "SSH public key for VM access"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "Public IP address allowed to SSH into the VM"
  type        = string
}
