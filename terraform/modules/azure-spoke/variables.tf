variable "project_id" {
  description = "GCP project that hosts the hub VPC."
  type        = string
}

variable "region" {
  description = "GCP region of the hub (VPN gateway and router)."
  type        = string
  default     = "asia-south1"
}

variable "domain" {
  description = "Root domain, for example gcpcloudhub.in."
  type        = string
}

variable "hub_network_id" {
  description = "ID of the hub VPC (output network_id of the gcp-hub module)."
  type        = string
}

variable "hub_dns_forwarder_ip" {
  description = "Inbound DNS forwarder IP in the hub subnet. Azure forwards the other environments' names here."
  type        = string
  default     = "10.10.0.3"
}

variable "azure_subdomain" {
  description = "Subdomain owned by Azure."
  type        = string
  default     = "azure"
}

variable "forward_subdomains" {
  description = "Subdomains the Azure DNS server forwards to the hub."
  type        = list(string)
  default     = ["gcp", "aws", "onprem"]
}

variable "location" {
  description = "Azure region. Must support availability zones (new VPN gateways need an AZ SKU)."
  type        = string
  default     = "centralindia"
}

variable "resource_group_name" {
  type    = string
  default = "rg-dns-hub-lab"
}

variable "vnet_cidr" {
  description = "Azure VNet range. Must sit inside 10.30.0.0/16 (the range the hub expects)."
  type        = string
  default     = "10.30.0.0/16"
}

variable "subnet_cidr" {
  type    = string
  default = "10.30.1.0/24"
}

variable "gateway_subnet_cidr" {
  description = "Subnet named GatewaySubnet for the VPN gateway (/27 or larger)."
  type        = string
  default     = "10.30.255.0/27"
}

variable "dns_vm_ip" {
  description = "Fixed private IP of the BIND9 server. Must be inside subnet_cidr (Azure reserves .0 to .3)."
  type        = string
  default     = "10.30.1.10"
}

variable "vm_size" {
  description = "VM size for the DNS server. If it is not available in the region, try Standard_B2s."
  type        = string
  default     = "Standard_B1s"
}

variable "records" {
  description = "A records in the Azure zone (name => IP)."
  type        = map(string)
  default = {
    web = "10.30.1.20"
    api = "10.30.1.21"
  }
}

variable "gateway_sku" {
  description = "VPN gateway SKU. New gateways must use an AZ SKU (non-AZ VpnGw1-5 can no longer be created). BGP needs VpnGw1AZ or higher."
  type        = string
  default     = "VpnGw1AZ"
}

variable "hub_asn" {
  description = "BGP ASN of the hub Cloud Router for the Azure VPN."
  type        = number
  default     = 64518
}

variable "azure_asn" {
  description = "BGP ASN of the Azure VPN gateway (not 65515, which Azure reserves)."
  type        = number
  default     = 65010
}

variable "tunnel_inside_cidr" {
  description = "Link-local /30 for BGP, from Azure's APIPA range 169.254.21.0 to 169.254.22.255. Azure takes .1, the hub takes .2."
  type        = string
  default     = "169.254.21.0/30"
}

variable "gcp_prefixes" {
  description = "GCP prefixes Azure should send to the tunnel (also learned by BGP)."
  type        = list(string)
  default     = ["10.10.0.0/24", "35.199.192.0/19"]
}

variable "cloud_dns_source_range" {
  description = "Range Cloud DNS forwards queries from. Azure needs a route back to it."
  type        = string
  default     = "35.199.192.0/19"
}

variable "hub_ha_vpn_gateway_id" {
  description = "ID of the existing hub HA VPN gateway (the default quota allows only 2 gateways per region, so it is shared)."
  type        = string
}

variable "hub_ha_vpn_gateway_ips" {
  description = "Public IPs of the hub HA VPN gateway interfaces (index 0 and 1)."
  type        = list(string)
}

variable "hub_vpn_interface" {
  description = "Hub gateway interface used for Azure. The on-prem tunnel also uses interface 0 (different peer IP), AWS uses interface 1."
  type        = number
  default     = 0
}

variable "enable_app_page" {
  description = "Run a tiny web page on the DNS server (port 80, private networks only) and add an app record, so the dashboard can show which machine answered."
  type        = bool
  default     = false
}
