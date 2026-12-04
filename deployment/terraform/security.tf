resource "azurerm_network_security_group" "uvms" {
  name                = "${var.project_name}-nsg"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.uvms.name
  tags                = local.tags

  # SSH only from the Jenkins egress IP.
  security_rule {
    name                       = "Allow-SSH-From-Admin"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_cidr
    destination_address_prefix = "*"
  }

  # The application (nginx container). MongoDB and the Node API are never
  # published on the host, so no other inbound port is opened.
  security_rule {
    name                       = "Allow-HTTP"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "8080"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}
