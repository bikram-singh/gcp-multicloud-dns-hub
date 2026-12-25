# HA VPN with BGP between the hub VPC and the simulated on-prem VPC.
# VPC peering cannot carry DNS forwarding, so a VPN (as in a real data center) is required.

resource "random_password" "shared" {
  length  = 32
  special = false
}

# --- Cloud Routers ---------------------------------------------------------
# The hub gets a separate router for the VPN so the existing NAT router stays untouched.
resource "google_compute_router" "hub_vpn" {
  project = var.project_id
  name    = "hub-vpn-router"
  region  = var.region
  network = var.hub_network_id

  bgp {
    asn               = var.hub_asn
    advertise_mode    = "CUSTOM"
    advertised_groups = ["ALL_SUBNETS"]

    # Cloud DNS forwards queries from this range. On-prem needs a route back to it.
    advertised_ip_ranges {
      range       = var.cloud_dns_source_range
      description = "Cloud DNS forwarding source range"
    }
  }
}

resource "google_compute_router" "onprem" {
  project = var.project_id
  name    = "${var.network_name}-router"
  region  = var.region
  network = google_compute_network.onprem.id

  bgp {
    asn = var.onprem_asn
  }
}

resource "google_compute_router_nat" "onprem" {
  project                            = var.project_id
  name                               = "${var.network_name}-nat"
  router                             = google_compute_router.onprem.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# --- Gateways --------------------------------------------------------------
resource "google_compute_ha_vpn_gateway" "hub" {
  project = var.project_id
  name    = "hub-ha-vpn"
  region  = var.region
  network = var.hub_network_id
}

resource "google_compute_ha_vpn_gateway" "onprem" {
  project = var.project_id
  name    = "${var.network_name}-ha-vpn"
  region  = var.region
  network = google_compute_network.onprem.id
}

# --- Tunnels (one per side and interface) ----------------------------------
resource "google_compute_vpn_tunnel" "hub" {
  count = var.vpn_tunnels

  project               = var.project_id
  name                  = "hub-to-onprem-${count.index}"
  region                = var.region
  vpn_gateway           = google_compute_ha_vpn_gateway.hub.id
  vpn_gateway_interface = count.index
  peer_gcp_gateway      = google_compute_ha_vpn_gateway.onprem.id
  shared_secret         = random_password.shared.result
  router                = google_compute_router.hub_vpn.id
  ike_version           = 2
}

resource "google_compute_vpn_tunnel" "onprem" {
  count = var.vpn_tunnels

  project               = var.project_id
  name                  = "onprem-to-hub-${count.index}"
  region                = var.region
  vpn_gateway           = google_compute_ha_vpn_gateway.onprem.id
  vpn_gateway_interface = count.index
  peer_gcp_gateway      = google_compute_ha_vpn_gateway.hub.id
  shared_secret         = random_password.shared.result
  router                = google_compute_router.onprem.id
  ike_version           = 2
}

# --- BGP sessions ----------------------------------------------------------
# Link-local /30 per tunnel: 169.254.10.0/30 and 169.254.11.0/30 (.1 = hub, .2 = on-prem).
resource "google_compute_router_interface" "hub" {
  count = var.vpn_tunnels

  project    = var.project_id
  name       = "hub-if-${count.index}"
  router     = google_compute_router.hub_vpn.name
  region     = var.region
  ip_range   = "169.254.${10 + count.index}.1/30"
  vpn_tunnel = google_compute_vpn_tunnel.hub[count.index].name
}

resource "google_compute_router_peer" "hub" {
  count = var.vpn_tunnels

  project                   = var.project_id
  name                      = "hub-peer-${count.index}"
  router                    = google_compute_router.hub_vpn.name
  region                    = var.region
  peer_ip_address           = "169.254.${10 + count.index}.2"
  peer_asn                  = var.onprem_asn
  advertised_route_priority = 100
  interface                 = google_compute_router_interface.hub[count.index].name
}

resource "google_compute_router_interface" "onprem" {
  count = var.vpn_tunnels

  project    = var.project_id
  name       = "onprem-if-${count.index}"
  router     = google_compute_router.onprem.name
  region     = var.region
  ip_range   = "169.254.${10 + count.index}.2/30"
  vpn_tunnel = google_compute_vpn_tunnel.onprem[count.index].name
}

resource "google_compute_router_peer" "onprem" {
  count = var.vpn_tunnels

  project                   = var.project_id
  name                      = "onprem-peer-${count.index}"
  router                    = google_compute_router.onprem.name
  region                    = var.region
  peer_ip_address           = "169.254.${10 + count.index}.1"
  peer_asn                  = var.hub_asn
  advertised_route_priority = 100
  interface                 = google_compute_router_interface.onprem[count.index].name
}
