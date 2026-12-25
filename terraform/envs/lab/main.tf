provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  # Domains the hub is authoritative for or forwards. Every spoke peers these to the hub,
  # so adding AWS, Azure or on-prem forwarding zones later needs no spoke changes.
  hub_domains = [for s in var.hub_subdomains : "${s}.${var.domain}."]
}

# ---------------------------------------------------------------------------
# Hub: VPC, private zone, inbound policy, forwarding zones, optional public zone
# ---------------------------------------------------------------------------
module "gcp_hub" {
  source = "../../modules/gcp-hub"

  project_id = var.project_id
  region     = var.region
  zone       = var.zone
  domain     = var.domain

  create_public_zone        = var.create_public_zone
  public_zone_domain        = var.public_zone_domain
  existing_public_zone_name = var.existing_public_zone_name
  public_zone_project       = var.public_zone_project
  public_records            = var.public_records
  enable_dnssec             = var.enable_dnssec

  create_test_vm = var.create_test_vm
  enable_nat     = var.enable_nat

  # Filled in later, once the AWS, Azure and on-prem DNS servers exist.
  forwarding_zones = var.forwarding_zones
}

# ---------------------------------------------------------------------------
# Spokes: separate VPCs that resolve everything through the hub (DNS peering)
# ---------------------------------------------------------------------------
module "spoke" {
  source   = "../../modules/gcp-spoke"
  for_each = var.spokes

  project_id     = var.project_id
  name           = "spoke-${each.key}"
  region         = var.region
  zone           = var.zone
  subnet_cidr    = each.value.subnet_cidr
  hub_network_id = module.gcp_hub.network_id
  peered_domains = local.hub_domains

  create_test_vm = var.create_test_vm
  enable_nat     = var.enable_nat

  # Makes sure the DNS and Compute APIs are enabled before the spokes are built.
  depends_on = [module.gcp_hub]
}

# ---------------------------------------------------------------------------
# Response policy: override answers for chosen names in every VPC
# ---------------------------------------------------------------------------
module "response_policy" {
  count  = var.enable_response_policy ? 1 : 0
  source = "../../modules/dns-response-policy"

  project_id  = var.project_id
  network_ids = concat([module.gcp_hub.network_id], [for s in module.spoke : s.network_id])
  rules       = var.response_policy_rules

  depends_on = [module.gcp_hub]
}
