# The one-URL dashboard: a small VM in the hub VPC. It asks the hub resolver for
# app.<env>.<domain> for every environment, opens each name over HTTP, and shows the result.
# It is the only public piece of the lab, and port 80 is open to your own IP address only.

locals {
  create_public_record = var.public_zone_name != "" && var.public_record_name != ""
}

resource "google_compute_address" "dashboard" {
  project      = var.project_id
  name         = "${var.name}-ip"
  region       = var.region
  address_type = "EXTERNAL"
}

resource "google_compute_firewall" "http" {
  project   = var.project_id
  name      = "${var.name}-allow-http-owner"
  network   = var.network_name
  direction = "INGRESS"

  source_ranges = var.allowed_source_ranges
  target_tags   = ["dashboard"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

resource "google_compute_instance" "dashboard" {
  project      = var.project_id
  name         = var.name
  zone         = var.zone
  machine_type = "e2-micro"

  # "dns-test" also lets the hub's existing IAP SSH rule apply to this VM.
  tags = ["dashboard", "dns-test"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = var.subnet_id

    access_config {
      nat_ip = google_compute_address.dashboard.address
    }
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata_startup_script = templatefile("${path.module}/dashboard.tftpl", {
    domain         = var.domain
    vm_name        = var.name
    envs           = join(",", var.enabled_envs)
    node_app_py    = file("${path.module}/../app-assets/node_app.py")
    dashboard_py   = file("${path.module}/../app-assets/dashboard.py")
    dashboard_html = file("${path.module}/../app-assets/dashboard.html")
  })
}

# app.gcp.<domain> is the dashboard VM itself, in the private zone (resolvable inside the VPCs only).
resource "google_dns_record_set" "app_gcp" {
  project      = var.project_id
  managed_zone = var.private_zone_name
  name         = "app.${var.private_zone_dns_name}"
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_instance.dashboard.network_interface[0].network_ip]
}

# The public name of the dashboard, in the public zone.
resource "google_dns_record_set" "public" {
  count = local.create_public_record ? 1 : 0

  project      = coalesce(var.public_zone_project, var.project_id)
  managed_zone = var.public_zone_name
  name         = var.public_record_name
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_address.dashboard.address]
}
