provider "google" {
  project = var.project_id
  region  = var.region
}

# The AWS provider is configured from the AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY
# environment variables. With enable_aws = false it skips credential checks, so the lab
# still plans and applies without AWS access.
provider "aws" {
  region = var.aws_region

  skip_credentials_validation = !var.enable_aws
  skip_requesting_account_id  = !var.enable_aws
  skip_metadata_api_check     = !var.enable_aws

  default_tags {
    tags = {
      Project = "gcp-multicloud-dns-hub"
    }
  }
}

# The Azure provider uses your "az login" session when enable_azure = true.
# With enable_azure = false it is given unused placeholder credentials, so plan and apply
# work without any Azure login.
provider "azurerm" {
  features {}

  subscription_id = var.enable_azure ? var.azure_subscription_id : "00000000-0000-0000-0000-000000000000"
  # Registering ~50 resource providers at once fails from Cloud Shell, and this lab only needs
  # Microsoft.Network and Microsoft.Compute, which are registered once with the az CLI.
  skip_provider_registration = true

  tenant_id     = var.enable_azure ? null : "00000000-0000-0000-0000-000000000000"
  client_id     = var.enable_azure ? null : "00000000-0000-0000-0000-000000000000"
  client_secret = var.enable_azure ? null : "unused"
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

  # The on-prem zone is forwarded to a small proxy VM in the hub (lab-only, see modules/onprem-sim/proxy.tf).
  # The on-prem zone is added automatically when the on-prem simulation is enabled.
  # AWS and Azure zones are added through var.forwarding_zones once those servers exist.
  forwarding_zones = merge(
    var.forwarding_zones,
    var.enable_onprem ? {
      onprem = {
        dns_name   = "onprem.${var.domain}."
        target_ips = [var.onprem_proxy_ip]
      }
    } : {},
    var.enable_aws ? {
      aws = {
        dns_name   = "aws.${var.domain}."
        target_ips = [var.aws_dns_ip]
      }
    } : {},
    var.enable_azure ? {
      azure = {
        dns_name   = "azure.${var.domain}."
        target_ips = [var.azure_dns_ip]
      }
    } : {}
  )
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

# ---------------------------------------------------------------------------
# Simulated on-prem: own VPC, BIND9 DNS server, HA VPN with BGP to the hub
# ---------------------------------------------------------------------------
module "onprem" {
  count  = var.enable_onprem ? 1 : 0
  source = "../../modules/onprem-sim"

  project_id = var.project_id
  region     = var.region
  zone       = var.zone
  domain     = var.domain

  hub_network_id       = module.gcp_hub.network_id
  hub_network_name     = module.gcp_hub.network_name
  hub_subnet_id        = module.gcp_hub.subnet_id
  proxy_ip             = var.onprem_proxy_ip
  hub_dns_forwarder_ip = var.hub_dns_forwarder_ip
  dns_vm_ip            = var.onprem_dns_ip
  vpn_tunnels          = var.onprem_vpn_tunnels
  enable_app_page      = var.enable_dashboard

  depends_on = [module.gcp_hub]
}

# ---------------------------------------------------------------------------
# AWS spoke: VPC, BIND9 server and Site-to-Site VPN with BGP to the hub
# ---------------------------------------------------------------------------
module "aws" {
  count  = var.enable_aws ? 1 : 0
  source = "../../modules/aws-spoke"

  project_id = var.project_id
  region     = var.region
  domain     = var.domain

  hub_network_id       = module.gcp_hub.network_id
  hub_dns_forwarder_ip = var.hub_dns_forwarder_ip
  dns_vm_ip            = var.aws_dns_ip
  aws_az               = "${var.aws_region}a"
  enable_app_page      = var.enable_dashboard

  # The default quota is 2 HA VPN gateways per region, so AWS shares the hub gateway
  # that the on-prem module creates (AWS uses interface 1, on-prem uses interface 0).
  hub_ha_vpn_gateway_id  = try(module.onprem[0].hub_ha_vpn_gateway_id, "")
  hub_ha_vpn_gateway_ips = try(module.onprem[0].hub_ha_vpn_gateway_ips, ["", ""])

  depends_on = [module.gcp_hub]
}

resource "terraform_data" "aws_needs_onprem" {
  count = var.enable_aws && !var.enable_onprem ? 1 : 0

  lifecycle {
    precondition {
      condition     = var.enable_onprem
      error_message = "enable_aws needs enable_onprem = true, because both VPNs share the hub HA VPN gateway (quota: 2 gateways per region)."
    }
  }
}

# ---------------------------------------------------------------------------
# Azure spoke: VNet, BIND9 VM and VPN gateway with BGP to the hub
# ---------------------------------------------------------------------------
module "azure" {
  count  = var.enable_azure ? 1 : 0
  source = "../../modules/azure-spoke"

  project_id = var.project_id
  region     = var.region
  domain     = var.domain

  hub_network_id       = module.gcp_hub.network_id
  hub_dns_forwarder_ip = var.hub_dns_forwarder_ip
  dns_vm_ip            = var.azure_dns_ip
  location             = var.azure_location
  vm_size              = var.azure_vm_size
  enable_app_page      = var.enable_dashboard

  # Shares the hub HA VPN gateway with on-prem (Azure and on-prem both use interface 0,
  # with different peer IPs; AWS uses interface 1).
  hub_ha_vpn_gateway_id  = try(module.onprem[0].hub_ha_vpn_gateway_id, "")
  hub_ha_vpn_gateway_ips = try(module.onprem[0].hub_ha_vpn_gateway_ips, ["", ""])

  depends_on = [module.gcp_hub]
}

resource "terraform_data" "azure_checks" {
  count = var.enable_azure ? 1 : 0

  lifecycle {
    precondition {
      condition     = var.enable_onprem
      error_message = "enable_azure needs enable_onprem = true, because the VPNs share the hub HA VPN gateway (quota: 2 gateways per region)."
    }
    precondition {
      condition     = var.azure_subscription_id != ""
      error_message = "Set azure_subscription_id when enable_azure = true."
    }
  }
}

# ---------------------------------------------------------------------------
# One-URL dashboard: a VM in the hub that finds every environment by name
# ---------------------------------------------------------------------------
module "dashboard" {
  count  = var.enable_dashboard ? 1 : 0
  source = "../../modules/dashboard"

  project_id = var.project_id
  region     = var.region
  zone       = var.zone
  domain     = var.domain

  network_name          = module.gcp_hub.network_name
  subnet_id             = module.gcp_hub.subnet_id
  allowed_source_ranges = var.dashboard_allowed_cidrs
  enabled_envs = concat(
    ["gcp"],
    var.enable_aws ? ["aws"] : [],
    var.enable_azure ? ["azure"] : [],
    var.enable_onprem ? ["onprem"] : []
  )

  private_zone_name     = module.gcp_hub.gcp_private_zone_name
  private_zone_dns_name = module.gcp_hub.gcp_private_zone

  # Public name dashboard.gcp.<domain>, in the lab's public zone (skipped when there is none).
  public_zone_name    = module.gcp_hub.public_zone_name
  public_zone_project = module.gcp_hub.public_zone_project
  public_record_name  = "dashboard.gcp.${var.domain}."

  depends_on = [module.gcp_hub]
}

resource "terraform_data" "dashboard_checks" {
  count = var.enable_dashboard ? 1 : 0

  lifecycle {
    precondition {
      condition     = length(var.dashboard_allowed_cidrs) > 0
      error_message = "Set dashboard_allowed_cidrs to your own public IP, for example [\"203.0.113.7/32\"]."
    }
  }
}
