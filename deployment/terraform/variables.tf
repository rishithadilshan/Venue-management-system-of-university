variable "location" {
  description = "Azure deployment region"
  type        = string
  default     = "centralindia"
}

variable "resource_group_name" {
  description = "Azure resource group name"
  type        = string
  default     = "uvms-rg"
}

variable "project_name" {
  description = "Project resource prefix"
  type        = string
  default     = "uvms"
}

variable "vm_size" {
  description = "Azure virtual machine size"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  description = "Linux administrator username"
  type        = string
  default     = "azureuser"
}

variable "admin_ssh_public_key" {
  description = "SSH public key for VM access"
  type        = string
  sensitive   = true
}

variable "admin_cidr" {
  description = "Public IP allowed to SSH into the VM"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0))
    error_message = "Provide a valid CIDR address, for example 203.94.10.20/32."
  }
}

variable "os_disk_size_gb" {
  description = "Azure VM operating system disk size"
  type        = number
  default     = 30
}