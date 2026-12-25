# ---------------------------------------------------------------------------
# Split-horizon demo: the same name has a private answer inside the VPCs
# (from the private zone gcp.<domain>) and a different answer on the internet
# (from the public zone). Never put private IPs in the public zone.
# ---------------------------------------------------------------------------
locals {
  public_zone_domain    = var.public_zone_domain != "" ? var.public_zone_domain : var.domain
  manage_public_records = var.create_public_zone || var.existing_public_zone_name != ""
  public_zone_name      = var.create_public_zone ? google_dns_managed_zone.public[0].name : var.existing_public_zone_name
  public_zone_project   = var.create_public_zone ? var.project_id : coalesce(var.public_zone_project, var.project_id)
}

resource "google_dns_record_set" "public" {
  for_each = local.manage_public_records ? var.public_records : {}

  project      = local.public_zone_project
  managed_zone = local.public_zone_name
  name         = "${each.key}.${var.domain}."
  type         = "A"
  ttl          = 300
  rrdatas      = [each.value]
}
