# Lab-only DNS proxy in the hub VPC.
#
# Why it exists: the simulated on-prem is itself a Google Cloud VPC, and every VPC
# has a built-in return path for 35.199.192.0/19 that points at its own Cloud DNS.
# BIND's replies to the hub's Cloud DNS therefore never enter the VPN tunnel.
# A real data center (or AWS/Azure) has no such path, so it does not need this VM.
# Cloud DNS forwards to this proxy (a target inside the hub VPC), and the proxy
# forwards to on-prem BIND over the VPN with its own 10.10.0.x source address.

resource "google_compute_firewall" "proxy_dns" {
  project   = var.project_id
  name      = "${var.hub_network_name}-allow-dns-to-proxy"
  network   = var.hub_network_name
  direction = "INGRESS"

  source_ranges = [var.cloud_dns_source_range]
  target_tags   = ["onprem-dns-proxy"]

  allow {
    protocol = "udp"
    ports    = ["53"]
  }

  allow {
    protocol = "tcp"
    ports    = ["53"]
  }
}

resource "google_compute_firewall" "proxy_ssh" {
  project   = var.project_id
  name      = "${var.hub_network_name}-allow-iap-ssh-proxy"
  network   = var.hub_network_name
  direction = "INGRESS"

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["onprem-dns-proxy"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_instance" "proxy" {
  project      = var.project_id
  name         = "hub-dns-proxy"
  zone         = var.zone
  machine_type = "e2-micro"
  tags         = ["onprem-dns-proxy"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = var.hub_subnet_id
    network_ip = var.proxy_ip
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    for i in 1 2 3 4 5 6; do
      apt-get update -y && apt-get install -y bind9 dnsutils && break
      sleep 15
    done

    cat > /etc/bind/named.conf.options <<'CONF'
    options {
      directory "/var/cache/bind";
      listen-on { any; };
      allow-query { ${var.cloud_dns_source_range}; 10.0.0.0/8; localhost; };
      recursion yes;
      allow-recursion { ${var.cloud_dns_source_range}; localhost; };
      dnssec-validation no;
    };
    CONF

    cat > /etc/bind/named.conf.local <<'CONF'
    zone "${local.onprem_domain}" {
      type forward;
      forward only;
      forwarders { ${var.dns_vm_ip}; };
    };
    CONF

    systemctl enable bind9
    systemctl restart bind9
  EOT

  depends_on = [google_compute_router_peer.hub]
}
