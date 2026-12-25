# Permanent public zone for the whole domain.
# Kept in its own folder and state so that destroying the lab never touches it.

resource "google_project_service" "dns" {
  project            = var.project_id
  service            = "dns.googleapis.com"
  disable_on_destroy = false
}

resource "google_dns_managed_zone" "public" {
  project     = var.project_id
  name        = var.zone_name
  dns_name    = "${var.domain}."
  description = "Public zone for ${var.domain} (moved from Hostinger)"
  visibility  = "public"

  # DNSSEC stays off. A stale DS record at the registrar breaks resolution.
  dnssec_config {
    state = "off"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.dns]
}

resource "google_dns_record_set" "this" {
  for_each = local.records

  project      = var.project_id
  managed_zone = google_dns_managed_zone.public.name
  name         = each.value.name == "" ? "${var.domain}." : "${each.value.name}.${var.domain}."
  type         = each.value.type
  ttl          = each.value.ttl
  rrdatas      = each.value.rrdatas
}

# Delegates gcp.<domain> to the lab's own public zone (works here because Cloud DNS allows NS records).
resource "google_dns_record_set" "gcp_delegation" {
  count = length(var.gcp_delegation_nameservers) > 0 ? 1 : 0

  project      = var.project_id
  managed_zone = google_dns_managed_zone.public.name
  name         = "gcp.${var.domain}."
  type         = "NS"
  ttl          = 300
  rrdatas      = var.gcp_delegation_nameservers
}
