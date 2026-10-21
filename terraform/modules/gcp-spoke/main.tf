# ---------------------------------------------------------------------------
# Spoke network
# ---------------------------------------------------------------------------
resource "google_compute_network" "spoke" {
  project                 = var.project_id
  name                    = var.name
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "spoke" {
  project                  = var.project_id
  name                     = "${var.name}-${var.region}"
  region                   = var.region
  network                  = google_compute_network.spoke.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

# SSH to the test VM through Identity-Aware Proxy (no public IP needed).
resource "google_compute_firewall" "allow_iap_ssh" {
  project   = var.project_id
  name      = "${var.name}-allow-iap-ssh"
  network   = google_compute_network.spoke.name
  direction = "INGRESS"

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["dns-test"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# ---------------------------------------------------------------------------
# Cloud NAT (optional) so the test VM can install packages
# ---------------------------------------------------------------------------
resource "google_compute_router" "spoke" {
  count   = var.enable_nat ? 1 : 0
  project = var.project_id
  name    = "${var.name}-router"
  region  = var.region
  network = google_compute_network.spoke.id
}

resource "google_compute_router_nat" "spoke" {
  count                              = var.enable_nat ? 1 : 0
  project                            = var.project_id
  name                               = "${var.name}-nat"
  router                             = google_compute_router.spoke[0].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# ---------------------------------------------------------------------------
# DNS peering: the spoke has no records of its own. Every query for a peered
# domain is answered in the context of the hub network, which holds the private
# zones and the forwarding zones to AWS, Azure and on-prem.
# ---------------------------------------------------------------------------
resource "google_dns_managed_zone" "peering" {
  for_each = toset(var.peered_domains)

  project     = var.project_id
  name        = "peer-${var.name}-${replace(trimsuffix(each.value, "."), ".", "-")}"
  dns_name    = each.value
  visibility  = "private"
  description = "Resolve ${each.value} through the hub network (DNS peering)"

  private_visibility_config {
    networks {
      network_url = google_compute_network.spoke.id
    }
  }

  peering_config {
    target_network {
      network_url = var.hub_network_id
    }
  }
}

# A network can have only one DNS server policy. Here it is used for query logging.
resource "google_dns_policy" "logging" {
  count = var.enable_dns_logging ? 1 : 0

  project        = var.project_id
  name           = "${var.name}-dns-logging"
  description    = "Log DNS queries made from ${var.name}"
  enable_logging = true

  networks {
    network_url = google_compute_network.spoke.id
  }
}

# ---------------------------------------------------------------------------
# Test VM (optional)
# ---------------------------------------------------------------------------
resource "google_compute_instance" "test" {
  count = var.create_test_vm ? 1 : 0

  project      = var.project_id
  name         = "dns-test-${var.name}"
  zone         = var.zone
  machine_type = "e2-micro"
  tags         = ["dns-test"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.spoke.id
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    apt-get update -y
    apt-get install -y dnsutils
  EOT

  depends_on = [google_compute_router_nat.spoke]
}
