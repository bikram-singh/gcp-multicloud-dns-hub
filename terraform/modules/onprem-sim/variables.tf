variable "project_id" {
  description = "GCP project that hosts the simulated on-prem network."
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

variable "network_name" {
  description = "Name of the simulated on-prem VPC."
  type        = string
  default     = "onprem-vpc"
}

variable "subnet_cidr" {
  description = "Subnet of the simulated data center. Must sit inside 10.40.0.0/16 (the range the hub allows) and not overlap the hub or spokes."
  type        = string
  default     = "10.40.1.0/24"
}

variable "dns_vm_ip" {
  description = "Fixed internal IP of the BIND9 server. Must be inside subnet_cidr."
  type        = string
  default     = "10.40.1.10"
}

variable "hub_network_id" {
  description = "ID of the hub VPC (output network_id of the gcp-hub module)."
  type        = string
}

variable "hub_dns_forwarder_ip" {
  description = "Inbound DNS forwarder IP in the hub subnet. Check with: gcloud compute addresses list --filter='purpose=DNS_RESOLVER'."
  type        = string
  default     = "10.10.0.3"
}

variable "domain" {
  description = "Base domain (no trailing dot)."
  type        = string
  default     = "gcpcloudhub.in"
}

variable "onprem_subdomain" {
  description = "Subdomain that the on-prem DNS server owns."
  type        = string
  default     = "onprem"
}

variable "forward_subdomains" {
  description = "Subdomains that BIND forwards to the hub (owned by GCP, AWS and Azure)."
  type        = list(string)
  default     = ["gcp", "aws", "azure"]
}

variable "records" {
  description = "A records served by the on-prem DNS server (name relative to the on-prem subdomain => IPv4). They only need to exist in DNS."
  type        = map(string)
  default = {
    db  = "10.40.1.20"
    erp = "10.40.1.21"
  }
}

variable "hub_asn" {
  description = "Private BGP ASN of the hub Cloud Router."
  type        = number
  default     = 64514
}

variable "onprem_asn" {
  description = "Private BGP ASN of the on-prem Cloud Router."
  type        = number
  default     = 64515
}

variable "vpn_tunnels" {
  description = "Tunnels per side: 1 is enough for the lab and halves the VPN cost, 2 gives the full HA setup and a failover demo."
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2], var.vpn_tunnels)
    error_message = "vpn_tunnels must be 1 or 2."
  }
}

variable "cloud_dns_source_range" {
  description = "Source range Cloud DNS uses when it forwards queries. The hub router must advertise it so replies come back over the VPN."
  type        = string
  default     = "35.199.192.0/19"
}

variable "hub_network_name" {
  description = "Name of the hub VPC (output network_name of the gcp-hub module)."
  type        = string
}

variable "hub_subnet_id" {
  description = "ID of the hub subnet where the DNS proxy VM is placed."
  type        = string
}

variable "proxy_ip" {
  description = "Fixed IP of the hub DNS proxy VM. Must be free inside the hub subnet and match onprem_proxy_ip in the lab env."
  type        = string
  default     = "10.10.0.60"
}

variable "enable_app_page" {
  description = "Run a tiny web page on the DNS server (port 80, private networks only) and add an app record, so the dashboard can show which machine answered."
  type        = bool
  default     = false
}
