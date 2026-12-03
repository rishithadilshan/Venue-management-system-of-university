variable "location" {
  description = "Azure region for deployment"
  type        = string
  default     = "Central India"
}

variable "resource_group_name" {
  description = "Azure resource group name"
  type        = string
  default     = "uvms-rg"
}

variable "project_name" {
  description = "Project name used to name Azure resources"
  type        = string
  default     = "uvms"
}

variable "vm_size" {
  description = "Azure virtual machine size"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  description = "Linux administrator username for the VM"
  type        = string
  default     = "azureuser"
}

variable "admin_ssh_public_key" {
  description = "SSH public key installed on the VM"
  type        = string
}

variable "admin_cidr" {
  description = "CIDR range allowed to connect to SSH"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0))
    error_message = "Provide a valid CIDR range, preferably your public IP followed by /32."
  }
}

variable "root_volume_size" {
  description = "Azure VM OS disk size in GB"
  type        = number
  default     = 20

  validation {
    condition     = var.root_volume_size >= 20
    error_message = "The OS disk size must be at least 20 GB."
  }
}