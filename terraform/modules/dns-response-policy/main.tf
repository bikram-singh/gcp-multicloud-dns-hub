# A response policy overrides answers for specific names, ahead of every zone
# (private, forwarding, peering). Typical uses: sinkhole a bad domain, or point
# a name at an internal address. A network can be attached to only one policy.
resource "google_dns_response_policy" "this" {
  project              = var.project_id
  response_policy_name = var.name
  description          = var.description

  dynamic "networks" {
    for_each = toset(var.network_ids)
    content {
      network_url = networks.value
    }
  }
}

resource "google_dns_response_policy_rule" "rules" {
  for_each = var.rules

  project         = var.project_id
  response_policy = google_dns_response_policy.this.response_policy_name
  rule_name       = each.key
  dns_name        = each.value.dns_name

  local_data {
    local_datas {
      name    = each.value.dns_name
      type    = each.value.type
      ttl     = each.value.ttl
      rrdatas = each.value.rrdatas
    }
  }
}
