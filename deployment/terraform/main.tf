# 1. Azure Resource Group
resource "azurerm_linux_virtual_machine" "uvms" {
  name     = var.resource_group_name
  location = var.location
}

# 2. Virtual Network
resource "azurerm_virtual_network" "uvms" {
  name                = "uvms-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name
}

# 3. Subnet
resource "azurerm_subnet" "uvms" {
  name                 = "uvms-subnet"
  resource_group_name  = azurerm_resource_group.uvms.name
  virtual_network_name = azurerm_virtual_network.uvms.name
  address_prefixes     = ["10.0.1.0/24"]
}

# 4. Network Security Group
resource "azurerm_network_security_group" "uvms" {
  name                = "uvms-nsg"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  security_rule {
    name                       = "Allow-HTTP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.allowed_ssh_cidr
    destination_address_prefix = "*"
  }
}

# 5. Public IP
resource "azurerm_public_ip" "uvms" {
  name                = "uvms-public-ip"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

# 6. Network Interface
resource "azurerm_network_interface" "uvms" {
  name                = "uvms-nic"
  location            = azurerm_resource_group.uvms.location
  resource_group_name = azurerm_resource_group.uvms.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.uvms.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.uvms.id
  }
}

# 7. Connect NSG to Network Interface
resource "azurerm_network_interface_security_group_association" "uvms" {
  network_interface_id      = azurerm_network_interface.uvms.id
  network_security_group_id = azurerm_network_security_group.uvms.id
}

# 8. Ubuntu Virtual Machine
resource "azurerm_linux_virtual_machine" "uvms" {
  name                = var.vm_name
  resource_group_name = azurerm_resource_group.uvms.name
  location            = azurerm_resource_group.uvms.location
  size                = "Standard_B2ls_v2"
  admin_username      = var.admin_username

  network_interface_ids = [
    azurerm_network_interface.uvms.id
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = 30
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  disable_password_authentication = true
}
