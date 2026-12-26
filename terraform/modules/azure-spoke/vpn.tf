# Site-to-Site VPN between the Azure VPN gateway and the hub HA VPN gateway.
# One tunnel with BGP, using Azure's APIPA range (169.254.21.0 to 169.254.22.255).
# The tunnel shares hub gateway interface 0 with the on-prem tunnel (a different peer IP),
# because the default quota allows only 2 HA VPN gateways per region.
# The Azure gateway is active-passive with one instance, so GCP may show a
# "tunnel not redundant" notice. That is expected in this lab.

resource "random_password" "psk" {
  length  = 32
  special = false
}

locals {
  psk       = random_password.psk.result
  azure_bgp = cidrhost(var.tunnel_inside_cidr, 1) # Azure side
  hub_bgp   = cidrhost(var.tunnel_inside_cidr, 2) # hub (GCP) side
}

# --- Azure side ------------------------------------------------------------
resource "azurerm_public_ip" "gateway" {
  name                = "azure-vpn-gw-pip"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
}

# Creating a VPN gateway takes 30 to 45 minutes.
resource "azurerm_virtual_network_gateway" "this" {
  name                = "azure-vpn-gw"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  type          = "Vpn"
  vpn_type      = "RouteBased"
  sku           = var.gateway_sku
  generation    = "Generation1"
  active_active = false
  enable_bgp    = true

  ip_configuration {
    name                          = "vnetGatewayConfig"
    public_ip_address_id          = azurerm_public_ip.gateway.id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.gateway.id
  }

  bgp_settings {
    asn = var.azure_asn

    peering_addresses {
      ip_configuration_name = "vnetGatewayConfig"
      apipa_addresses       = [local.azure_bgp]
    }
  }

  timeouts {
    create = "90m"
    update = "90m"
    delete = "90m"
  }
}

# Azure's picture of the GCP end of the tunnel.
resource "azurerm_local_network_gateway" "gcp" {
  name                = "gcp-hub-lng"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  gateway_address     = var.hub_ha_vpn_gateway_ips[var.hub_vpn_interface]
  address_space       = var.gcp_prefixes

  bgp_settings {
    asn                 = var.hub_asn
    bgp_peering_address = local.hub_bgp
  }
}

resource "azurerm_virtual_network_gateway_connection" "gcp" {
  name                = "azure-to-gcp-hub"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  type                       = "IPsec"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.this.id
  local_network_gateway_id   = azurerm_local_network_gateway.gcp.id
  shared_key                 = local.psk
  connection_protocol        = "IKEv2"
  enable_bgp                 = true
}

# --- GCP side --------------------------------------------------------------
resource "google_compute_external_vpn_gateway" "azure" {
  project         = var.project_id
  name            = "azure-vpn-gateway"
  redundancy_type = "SINGLE_IP_INTERNALLY_REDUNDANT"

  interface {
    id         = 0
    ip_address = azurerm_public_ip.gateway.ip_address
  }
}

resource "google_compute_router" "hub_azure" {
  project = var.project_id
  name    = "hub-vpn-router-azure"
  region  = var.region
  network = var.hub_network_id

  bgp {
    asn               = var.hub_asn
    advertise_mode    = "CUSTOM"
    advertised_groups = ["ALL_SUBNETS"]

    # Cloud DNS forwards from this range. Azure needs a route back to it.
    advertised_ip_ranges {
      range       = var.cloud_dns_source_range
      description = "Cloud DNS forwarding source range"
    }
  }
}

resource "google_compute_vpn_tunnel" "azure" {
  project                         = var.project_id
  name                            = "hub-to-azure-0"
  region                          = var.region
  vpn_gateway                     = var.hub_ha_vpn_gateway_id
  vpn_gateway_interface           = var.hub_vpn_interface
  peer_external_gateway           = google_compute_external_vpn_gateway.azure.id
  peer_external_gateway_interface = 0
  shared_secret                   = local.psk
  router                          = google_compute_router.hub_azure.id
  ike_version                     = 2
}

# Link-local /30: Azure uses .1, the hub uses .2.
resource "google_compute_router_interface" "azure" {
  project    = var.project_id
  name       = "hub-azure-if-0"
  router     = google_compute_router.hub_azure.name
  region     = var.region
  ip_range   = "${local.hub_bgp}/30"
  vpn_tunnel = google_compute_vpn_tunnel.azure.name
}

resource "google_compute_router_peer" "azure" {
  project                   = var.project_id
  name                      = "hub-azure-peer-0"
  router                    = google_compute_router.hub_azure.name
  region                    = var.region
  peer_ip_address           = local.azure_bgp
  peer_asn                  = var.azure_asn
  advertised_route_priority = 100
  interface                 = google_compute_router_interface.azure.name
}
