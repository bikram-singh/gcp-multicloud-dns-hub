# Site-to-Site VPN between the AWS virtual private gateway and a new HA VPN gateway
# in the hub. One tunnel (AWS tunnel 1) is used with BGP. AWS tunnel 2 stays unused
# to keep the lab cheap, so the AWS console shows it as down. That is expected.

resource "random_password" "psk" {
  length  = 31
  special = false
}

locals {
  # AWS pre-shared keys must not start with 0.
  psk = "A${random_password.psk.result}"
}

# --- AWS side --------------------------------------------------------------
resource "aws_vpn_gateway" "this" {
  vpc_id          = aws_vpc.this.id
  amazon_side_asn = var.aws_asn

  tags = { Name = "aws-spoke-vgw" }
}

resource "aws_vpn_gateway_route_propagation" "this" {
  vpn_gateway_id = aws_vpn_gateway.this.id
  route_table_id = aws_route_table.this.id
}

resource "aws_customer_gateway" "hub" {
  bgp_asn    = var.hub_asn
  ip_address = google_compute_ha_vpn_gateway.hub_aws.vpn_interfaces[0].ip_address
  type       = "ipsec.1"

  tags = { Name = "gcp-hub-cgw" }
}

resource "aws_vpn_connection" "hub" {
  customer_gateway_id = aws_customer_gateway.hub.id
  vpn_gateway_id      = aws_vpn_gateway.this.id
  type                = "ipsec.1"
  static_routes_only  = false

  tunnel1_inside_cidr   = var.tunnel_inside_cidr
  tunnel1_preshared_key = local.psk
  tunnel1_ike_versions  = ["ikev2"]

  tags = { Name = "aws-to-gcp-hub" }
}

# --- GCP side --------------------------------------------------------------
resource "google_compute_ha_vpn_gateway" "hub_aws" {
  project = var.project_id
  name    = "hub-ha-vpn-aws"
  region  = var.region
  network = var.hub_network_id
}

resource "google_compute_external_vpn_gateway" "aws" {
  project         = var.project_id
  name            = "aws-vpn-gateway"
  redundancy_type = "SINGLE_IP_INTERNALLY_REDUNDANT"

  interface {
    id         = 0
    ip_address = aws_vpn_connection.hub.tunnel1_address
  }
}

resource "google_compute_router" "hub_aws" {
  project = var.project_id
  name    = "hub-vpn-router-aws"
  region  = var.region
  network = var.hub_network_id

  bgp {
    asn               = var.hub_asn
    advertise_mode    = "CUSTOM"
    advertised_groups = ["ALL_SUBNETS"]

    # Cloud DNS forwards from this range. AWS needs a route back to it.
    advertised_ip_ranges {
      range       = var.cloud_dns_source_range
      description = "Cloud DNS forwarding source range"
    }
  }
}

resource "google_compute_vpn_tunnel" "aws" {
  project                         = var.project_id
  name                            = "hub-to-aws-0"
  region                          = var.region
  vpn_gateway                     = google_compute_ha_vpn_gateway.hub_aws.id
  vpn_gateway_interface           = 0
  peer_external_gateway           = google_compute_external_vpn_gateway.aws.id
  peer_external_gateway_interface = 0
  shared_secret                   = local.psk
  router                          = google_compute_router.hub_aws.id
  ike_version                     = 2
}

# Link-local /30: AWS uses .1, the hub uses .2.
resource "google_compute_router_interface" "aws" {
  project    = var.project_id
  name       = "hub-aws-if-0"
  router     = google_compute_router.hub_aws.name
  region     = var.region
  ip_range   = "${cidrhost(var.tunnel_inside_cidr, 2)}/30"
  vpn_tunnel = google_compute_vpn_tunnel.aws.name
}

resource "google_compute_router_peer" "aws" {
  project                   = var.project_id
  name                      = "hub-aws-peer-0"
  router                    = google_compute_router.hub_aws.name
  region                    = var.region
  peer_ip_address           = cidrhost(var.tunnel_inside_cidr, 1)
  peer_asn                  = var.aws_asn
  advertised_route_priority = 100
  interface                 = google_compute_router_interface.aws.name
}
