locals {
  azure_domain    = "${var.azure_subdomain}.${var.domain}"
  forward_domains = [for s in var.forward_subdomains : "${s}.${var.domain}"]

  # With the app page enabled, app.<azure domain> points at this server itself.
  zone_records = merge(var.records, var.enable_app_page ? { app = var.dns_vm_ip } : {})
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
resource "azurerm_resource_group" "this" {
  name     = var.resource_group_name
  location = var.location

  tags = { project = "gcp-multicloud-dns-hub" }
}

resource "azurerm_virtual_network" "this" {
  name                = "azure-spoke-vnet"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_cidr]
}

resource "azurerm_subnet" "dns" {
  name                 = "dns-subnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.subnet_cidr]
}

# The VPN gateway subnet must be named exactly GatewaySubnet.
resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.gateway_subnet_cidr]
}

# Inbound from the internet stays closed (Azure's default deny). DNS is allowed only
# from Cloud DNS's forwarding range and from private ranges.
resource "azurerm_network_security_group" "dns" {
  name                = "azure-dns-nsg"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  security_rule {
    name                       = "allow-dns-udp"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_port_range          = "*"
    destination_port_range     = "53"
    source_address_prefixes    = [var.cloud_dns_source_range, "10.0.0.0/8"]
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "allow-dns-tcp"
    priority                   = 101
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "53"
    source_address_prefixes    = [var.cloud_dns_source_range, "10.0.0.0/8"]
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = var.enable_app_page ? [1] : []
    content {
      name                       = "allow-app-page-from-hub"
      priority                   = 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "80"
      source_address_prefix      = "10.10.0.0/16"
      destination_address_prefix = "*"
    }
  }

  security_rule {
    name                       = "allow-icmp-private"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Icmp"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "10.0.0.0/8"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "dns" {
  subnet_id                 = azurerm_subnet.dns.id
  network_security_group_id = azurerm_network_security_group.dns.id
}

# ---------------------------------------------------------------------------
# DNS server (BIND9). The public IP only gives the VM outbound internet for apt;
# no inbound rule allows traffic from the internet. Access is through
# "az vm run-command", so there is no SSH.
# ---------------------------------------------------------------------------
resource "random_password" "vm" {
  length           = 24
  special          = true
  override_special = "!@#%^*-_"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
}

resource "azurerm_public_ip" "vm" {
  name                = "azure-dns-pip"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "dns" {
  name                = "azure-dns-nic"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.dns.id
    private_ip_address_allocation = "Static"
    private_ip_address            = var.dns_vm_ip
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
}

resource "azurerm_linux_virtual_machine" "dns" {
  name                  = "azure-dns"
  location              = azurerm_resource_group.this.location
  resource_group_name   = azurerm_resource_group.this.name
  size                  = var.vm_size
  admin_username        = "azureuser"
  admin_password        = random_password.vm.result
  network_interface_ids = [azurerm_network_interface.dns.id]

  disable_password_authentication = false

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = base64encode(templatefile("${path.module}/bind.tftpl", {
    azure_domain     = local.azure_domain
    forward_domains  = local.forward_domains
    hub_forwarder_ip = var.hub_dns_forwarder_ip
    dns_vm_ip        = var.dns_vm_ip
    records          = local.zone_records
    enable_app_page  = var.enable_app_page
    app_py           = file("${path.module}/../app-assets/node_app.py")
    app_cloud        = "azure"
    app_label        = "Azure"
    app_vm           = "azure-dns"
    app_note         = "Azure VM in a VNet, reached over a VPN gateway"
  }))

  # Azure flips this platform setting by itself, which would show as a pointless change on every plan.
  lifecycle {
    ignore_changes = [vm_agent_platform_updates_enabled]
  }
}
