variable "resource_group_name" {
  description = "Existing resource group created by azure-bootstrap.sh. Terraform manages resources inside it but not the group itself."
  type        = string
  default     = "uvms-rg"
}

variable "project_name" {
  description = "Project name used to name Azure resources"
  type        = string
  default     = "uvms"
}

variable "vm_size" {
  description = "Azure virtual machine size. Check availability with: az vm list-skus --location <region> --size Standard_B --output table"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  description = "Linux administrator username for the VM"
  type        = string
  default     = "azureuser"
}

variable "admin_ssh_public_key" {
  description = "SSH public key installed on the VM (the Jenkins pipeline derives it from the private key credential)"
  type        = string
}

variable "admin_cidr" {
  description = "CIDR range allowed to connect to SSH (the Jenkins egress IP followed by /32)"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "Provide a valid CIDR range, preferably your public IP followed by /32. 0.0.0.0/0 is not allowed."
  }
}

variable "root_volume_size" {
  description = "Azure VM OS disk size in GB"
  type        = number
  default     = 30

  validation {
    condition     = var.root_volume_size >= 30
    error_message = "The Ubuntu 24.04 image needs an OS disk of at least 30 GB."
  }
}
