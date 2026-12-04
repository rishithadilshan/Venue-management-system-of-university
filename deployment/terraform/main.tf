# Resource Group

resource "azurerm_resource_group" "uvms" {
  name     = var.resource_group_name
  location = var.location

  tags = {
    Project     = "UVMS"
    Environment = "Production"
    ManagedBy   = "Terraform"
  }
}

# Virtual Network

resource "azurerm_virtual_network" "uvms" {
  name                = "${var.project_name}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name
}

# Subnet

resource "azurerm_subnet" "uvms" {
  name                 = "${var.project_name}-subnet"
  resource_group_name  = azurerm_resource_group.uvms.name
  virtual_network_name = azurerm_virtual_network.uvms.name
  address_prefixes     = ["10.0.1.0/24"]
}

<<<<<<< HEAD
resource "azurerm_public_ip" "uvms" {
  name                = "${var.project_name}-public-ip"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.uvms.name
  allocation_method   = "Static"
  sku                 = "Standard"
<<<<<<< HEAD
=======
  tags                = local.tags
>>>>>>> ec24eff (Introduced a new Docker Compose file for production deployment on Azure VM.)
=======
# Network Security Group

resource "azurerm_network_security_group" "uvms" {
  name                = "${var.project_name}-nsg"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  # SSH - only from Jenkins public IP

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_cidr
    destination_address_prefix = "*"
  }

  # HTTP

  security_rule {
    name                       = "Allow-HTTP"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # HTTPS

  security_rule {
    name                       = "Allow-HTTPS"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
>>>>>>> 3039888 (Refactor Jenkins pipeline and Terraform configurations for Azure deployment)
}

# Associate NSG with Subnet

resource "azurerm_subnet_network_security_group_association" "uvms" {
  subnet_id                 = azurerm_subnet.uvms.id
  network_security_group_id = azurerm_network_security_group.uvms.id
}

# Public IP

resource "azurerm_public_ip" "uvms" {
  name                = "${var.project_name}-public-ip"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  allocation_method = "Static"
  sku               = "Standard"
}

# Network Interface

resource "azurerm_network_interface" "uvms" {
  name                = "${var.project_name}-nic"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.uvms.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.uvms.id
  }
}

# Linux Virtual Machine

resource "azurerm_linux_virtual_machine" "uvms" {
  name                = "${var.project_name}-vm"
  resource_group_name = azurerm_resource_group.uvms.name
  location            = azurerm_resource_group.uvms.location

  size           = var.vm_size
  admin_username = var.admin_username

  network_interface_ids = [
    azurerm_network_interface.uvms.id
  ]

  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.admin_ssh_public_key
  }

  os_disk {
    name                 = "${var.project_name}-os-disk"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  # Install Docker and Docker Compose

  custom_data = base64encode(<<-EOF
    #!/bin/bash

    set -eux

    apt-get update

    apt-get install -y \
      ca-certificates \
      curl \
      gnupg \
      openssh-server

    install -m 0755 -d /etc/apt/keyrings

    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
      -o /etc/apt/keyrings/docker.asc

    chmod a+r /etc/apt/keyrings/docker.asc

    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
      > /etc/apt/sources.list.d/docker.list

    apt-get update

    apt-get install -y \
      docker-ce \
      docker-ce-cli \
      containerd.io \
      docker-buildx-plugin \
      docker-compose-plugin

    systemctl enable docker
    systemctl start docker

    usermod -aG docker ${var.admin_username}
  EOF
  )

  tags = {
    Project     = "UVMS"
    Environment = "Production"
    ManagedBy   = "Terraform"
  }
}