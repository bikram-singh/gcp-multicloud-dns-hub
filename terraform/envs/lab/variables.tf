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
