resource "azurerm_resource_group" "uvms" {
  name     = var.resource_group_name
  location = var.location

  tags = {
    Project = "UVMS"
  }
}

resource "azurerm_virtual_network" "uvms" {
  name                = "${var.project_name}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name
}

resource "azurerm_subnet" "uvms" {
  name                 = "${var.project_name}-subnet"
  resource_group_name  = azurerm_resource_group.uvms.name
  virtual_network_name = azurerm_virtual_network.uvms.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_public_ip" "uvms" {
  name                = "${var.project_name}-public-ip"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_security_group" "uvms" {
  name                = "${var.project_name}-nsg"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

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
}

resource "azurerm_subnet_network_security_group_association" "uvms" {
  subnet_id                 = azurerm_subnet.uvms.id
  network_security_group_id = azurerm_network_security_group.uvms.id
}

resource "azurerm_network_interface" "uvms" {
  name                = "${var.project_name}-nic"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.uvms.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.uvms.id
  }
}

resource "azurerm_linux_virtual_machine" "uvms" {
  name                = "${var.project_name}-vm"
  computer_name       = "${var.project_name}-vm"
  resource_group_name = azurerm_resource_group.uvms.name
  location            = azurerm_resource_group.uvms.location
  size                = var.vm_size
  admin_username      = var.admin_username

  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.uvms.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.admin_ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = var.root_volume_size
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = base64encode(<<-EOF
    #!/bin/bash
    set -eux

    apt-get update
    apt-get install -y ca-certificates curl

    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
      -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc

    . /etc/os-release
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
      > /etc/apt/sources.list.d/docker.list

    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io \
      docker-buildx-plugin docker-compose-plugin openssh-server

    systemctl enable --now docker
    systemctl enable --now ssh
    usermod -aG docker ${var.admin_username}
  EOF
  )

  tags = {
    Project = "UVMS"
  }

  depends_on = [
    azurerm_subnet_network_security_group_association.uvms
  ]
}