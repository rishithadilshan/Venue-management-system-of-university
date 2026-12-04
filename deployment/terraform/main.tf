data "azurerm_resource_group" "uvms" {
  name = var.resource_group_name
}

locals {
  location = data.azurerm_resource_group.uvms.location

  tags = {
    Project   = "UVMS"
    ManagedBy = "Terraform"
  }
}

resource "azurerm_virtual_network" "uvms" {
  name                = "${var.project_name}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = local.location
  resource_group_name = data.azurerm_resource_group.uvms.name
  tags                = local.tags
}

resource "azurerm_subnet" "uvms" {
  name                 = "${var.project_name}-subnet"
  resource_group_name  = data.azurerm_resource_group.uvms.name
  virtual_network_name = azurerm_virtual_network.uvms.name
  address_prefixes     = ["10.0.1.0/24"]
}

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
}

resource "azurerm_subnet_network_security_group_association" "uvms" {
  subnet_id                 = azurerm_subnet.uvms.id
  network_security_group_id = azurerm_network_security_group.uvms.id
}

resource "azurerm_network_interface" "uvms" {
  name                = "${var.project_name}-nic"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.uvms.name
  tags                = local.tags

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
  resource_group_name = data.azurerm_resource_group.uvms.name
  location            = local.location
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

  custom_data = base64encode(templatefile("${path.module}/cloud-init.sh.tftpl", {
    admin_username = var.admin_username
  }))

  tags = local.tags

  lifecycle {
    # cloud-init only runs on first boot. Changing custom_data would force the
    # VM (and the database volume on it) to be destroyed and recreated.
    ignore_changes = [custom_data]
  }

  depends_on = [
    azurerm_subnet_network_security_group_association.uvms
  ]
}
