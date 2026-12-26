# Simulated on-prem data center: its own VPC, a BIND9 DNS server, and an HA VPN to the hub.

locals {
  onprem_domain   = "${var.onprem_subdomain}.${var.domain}"
  forward_domains = [for s in var.forward_subdomains : "${s}.${var.domain}"]

  # With the app page enabled, app.<onprem domain> points at this server itself.
  zone_records = merge(var.records, var.enable_app_page ? { app = var.dns_vm_ip } : {})
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
resource "google_compute_network" "onprem" {
  project                 = var.project_id
  name                    = var.network_name
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "onprem" {
  project                  = var.project_id
  name                     = "${var.network_name}-${var.region}"
  region                   = var.region
  network                  = google_compute_network.onprem.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

resource "google_compute_firewall" "allow_iap_ssh" {
  project   = var.project_id
  name      = "${var.network_name}-allow-iap-ssh"
  network   = google_compute_network.onprem.name
  direction = "INGRESS"

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["onprem-dns"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# DNS from the hub side: Cloud DNS forwards from 35.199.192.0/19, hub VMs use the hub range.
resource "google_compute_firewall" "allow_dns" {
  project   = var.project_id
  name      = "${var.network_name}-allow-dns"
  network   = google_compute_network.onprem.name
  direction = "INGRESS"

  source_ranges = [var.cloud_dns_source_range, "10.10.0.0/16", var.subnet_cidr]
  target_tags   = ["onprem-dns"]

  allow {
    protocol = "udp"
    ports    = ["53"]
  }

  allow {
    protocol = "tcp"
    ports    = ["53"]
  }
}

# The dashboard page, from the hub network only.
resource "google_compute_firewall" "allow_app_page" {
  count = var.enable_app_page ? 1 : 0

  project   = var.project_id
  name      = "${var.network_name}-allow-app-page"
  network   = google_compute_network.onprem.name
  direction = "INGRESS"

  source_ranges = ["10.10.0.0/16"]
  target_tags   = ["onprem-dns"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

resource "google_compute_firewall" "allow_icmp" {
  project   = var.project_id
  name      = "${var.network_name}-allow-icmp"
  network   = google_compute_network.onprem.name
  direction = "INGRESS"

  source_ranges = ["10.0.0.0/8"]

  allow {
    protocol = "icmp"
  }
}

# ---------------------------------------------------------------------------
# BIND9 server (no public IP; Cloud NAT is only used to install the package)
# ---------------------------------------------------------------------------
resource "google_compute_instance" "dns" {
  project      = var.project_id
  name         = "onprem-dns"
  zone         = var.zone
  machine_type = "e2-micro"
  tags         = ["onprem-dns"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.onprem.id
    network_ip = var.dns_vm_ip
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata_startup_script = templatefile("${path.module}/bind.tftpl", {
    onprem_domain    = local.onprem_domain
    forward_domains  = local.forward_domains
    hub_forwarder_ip = var.hub_dns_forwarder_ip
    dns_vm_ip        = var.dns_vm_ip
    records          = local.zone_records
    enable_app_page  = var.enable_app_page
    app_py           = file("${path.module}/../app-assets/node_app.py")
    app_cloud        = "gcp"
    app_label        = "On-prem"
    app_vm           = "onprem-dns"
    app_note         = "Simulated data center: a separate network behind its own VPN"
  })

  depends_on = [google_compute_router_nat.onprem]
}
