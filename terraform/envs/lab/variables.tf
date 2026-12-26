variable "project_id" {
  description = "GCP project ID for the lab."
  type        = string
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "zone" {
  type    = string
  default = "asia-south1-a"
}

variable "domain" {
  type    = string
  default = "gcpcloudhub.in"
}

variable "hub_subdomains" {
  description = "Subdomains the hub serves or forwards. Spokes peer all of them to the hub."
  type        = list(string)
  default     = ["gcp", "aws", "azure", "onprem"]
}

# --- Public zone and split-horizon -----------------------------------------

variable "create_public_zone" {
  description = "Create a new public zone for the domain in this project. Leave false if one already exists."
  type        = bool
  default     = false
}

variable "public_zone_domain" {
  description = "Domain of the public zone. Leave empty for the base domain, or set a subdomain such as gcp.gcpcloudhub.in to delegate only that subdomain."
  type        = string
  default     = ""
}

variable "existing_public_zone_name" {
  description = "Name of an existing public zone for the domain (used instead of creating one)."
  type        = string
  default     = ""
}

variable "public_zone_project" {
  description = "Project that holds the existing public zone. Defaults to project_id."
  type        = string
  default     = null
}

variable "public_records" {
  description = "Public A records for the split-horizon demo (name relative to the domain => IPv4)."
  type        = map(string)
  default = {
    "app1.gcp" = "203.0.113.10"
  }
}

variable "enable_dnssec" {
  type    = bool
  default = false
}

# --- Test VMs and NAT ------------------------------------------------------

variable "create_test_vm" {
  type    = bool
  default = true
}

variable "enable_nat" {
  type    = bool
  default = true
}

# --- Spokes ----------------------------------------------------------------

variable "spokes" {
  description = "Spoke VPCs (key => settings). Subnets must not overlap with each other or the hub."
  type = map(object({
    subnet_cidr = string
  }))
  default = {
    prod = { subnet_cidr = "10.10.10.0/24" }
    dev  = { subnet_cidr = "10.10.20.0/24" }
  }
}

# --- Response policy -------------------------------------------------------

variable "enable_response_policy" {
  type    = bool
  default = true
}

variable "response_policy_rules" {
  description = "Names to override in every VPC. dns_name needs a trailing dot."
  type = map(object({
    dns_name = string
    type     = optional(string, "A")
    ttl      = optional(number, 300)
    rrdatas  = list(string)
  }))
  default = {
    sinkhole-demo = {
      dns_name = "evil.example.com."
      rrdatas  = ["0.0.0.0"]
    }
  }
}

# --- Forwarding zones (filled in when AWS, Azure and on-prem exist) --------

variable "forwarding_zones" {
  type = map(object({
    dns_name   = string
    target_ips = list(string)
  }))
  default = {}
}

# --- Simulated on-prem (BIND9 VM + HA VPN) ---------------------------------

variable "enable_onprem" {
  description = "Build the simulated on-prem network, DNS server and HA VPN. The VPN bills by the hour: destroy after each session."
  type        = bool
  default     = false
}

variable "onprem_dns_ip" {
  description = "Internal IP of the on-prem BIND9 server (the hub forwards onprem.<domain> here)."
  type        = string
  default     = "10.40.1.10"
}

variable "onprem_vpn_tunnels" {
  description = "VPN tunnels per side: 1 (cheaper) or 2 (full HA, failover demo)."
  type        = number
  default     = 1
}

variable "hub_dns_forwarder_ip" {
  description = "Inbound DNS forwarder IP in the hub subnet. Check with: gcloud compute addresses list --filter='purpose=DNS_RESOLVER'."
  type        = string
  default     = "10.10.0.3"
}

variable "onprem_proxy_ip" {
  description = "Fixed IP of the hub DNS proxy VM used to reach the simulated on-prem (lab-only). Must be free in the hub subnet."
  type        = string
  default     = "10.10.0.60"
}

variable "enable_aws" {
  description = "Build the AWS spoke (VPC, BIND9 server, VPN). Needs AWS credentials in the environment."
  type        = bool
  default     = false
}

variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "aws_dns_ip" {
  description = "Fixed private IP of the AWS BIND9 server."
  type        = string
  default     = "10.20.1.10"
}

variable "enable_azure" {
  description = "Build the Azure spoke (VNet, BIND9 VM, VPN gateway with BGP). Needs enable_onprem = true because the VPNs share the hub gateway. The Azure VPN gateway bills by the hour."
  type        = bool
  default     = false
}

variable "azure_subscription_id" {
  description = "Azure subscription ID (a GUID, not a secret). Only needed when enable_azure = true."
  type        = string
  default     = ""
}

variable "azure_location" {
  description = "Azure region. Must support availability zones."
  type        = string
  default     = "centralindia"
}

variable "azure_dns_ip" {
  description = "Private IP of the Azure BIND9 server. The hub forwards azure.<domain> here."
  type        = string
  default     = "10.30.1.10"
}

variable "azure_vm_size" {
  description = "VM size of the Azure DNS server. Try Standard_B2s if Standard_B1s is not available in the region."
  type        = string
  default     = "Standard_B1s"
}

# --- One-URL dashboard -----------------------------------------------------

variable "enable_dashboard" {
  description = "Build the one-URL dashboard: a VM in the hub, a tiny page on each DNS server, and app.<env> records. The AWS, Azure and on-prem DNS servers are rebuilt once to add the page."
  type        = bool
  default     = false
}

variable "dashboard_allowed_cidrs" {
  description = "Public IP ranges allowed to open the dashboard, for example your own address as x.x.x.x/32. The page has no login, so never use 0.0.0.0/0."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.dashboard_allowed_cidrs, "0.0.0.0/0") && alltrue([for c in var.dashboard_allowed_cidrs : can(cidrnetmask(c))])
    error_message = "Use valid IPv4 ranges such as 203.0.113.7/32, and not 0.0.0.0/0."
  }
}
