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
  description = "Inbound DNS forwarder IP in the hub subnet. AWS forwards the other environments' names here."
  type        = string
  default     = "10.10.0.3"
}

variable "aws_subdomain" {
  description = "Subdomain owned by AWS."
  type        = string
  default     = "aws"
}

variable "forward_subdomains" {
  description = "Subdomains the AWS DNS server forwards to the hub."
  type        = list(string)
  default     = ["gcp", "onprem", "azure"]
}

variable "aws_az" {
  description = "Availability zone for the DNS server subnet."
  type        = string
  default     = "ap-south-1a"
}

variable "vpc_cidr" {
  description = "AWS VPC range. Must sit inside 10.20.0.0/16 (the range the hub allows)."
  type        = string
  default     = "10.20.0.0/16"
}

variable "subnet_cidr" {
  type    = string
  default = "10.20.1.0/24"
}

variable "dns_vm_ip" {
  description = "Fixed private IP of the BIND9 server. Must be inside subnet_cidr (AWS reserves .1 to .3)."
  type        = string
  default     = "10.20.1.10"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "records" {
  description = "A records in the AWS zone (name => IP)."
  type        = map(string)
  default = {
    web = "10.20.1.20"
    api = "10.20.1.21"
  }
}

variable "hub_asn" {
  description = "BGP ASN of the hub Cloud Router for the AWS VPN."
  type        = number
  default     = 64516
}

variable "aws_asn" {
  description = "BGP ASN of the AWS virtual private gateway."
  type        = number
  default     = 64512
}

variable "tunnel_inside_cidr" {
  description = "Link-local /30 for BGP on tunnel 1. AWS takes .1, the hub takes .2."
  type        = string
  default     = "169.254.20.0/30"
}

variable "cloud_dns_source_range" {
  description = "Range Cloud DNS forwards queries from. AWS needs a route back to it."
  type        = string
  default     = "35.199.192.0/19"
}

variable "hub_ha_vpn_gateway_id" {
  description = "ID of the existing hub HA VPN gateway (the default quota allows only 2 gateways per region, so it is shared with the on-prem VPN)."
  type        = string
}

variable "hub_ha_vpn_gateway_ips" {
  description = "Public IPs of the hub HA VPN gateway interfaces (index 0 and 1)."
  type        = list(string)
}

variable "hub_vpn_interface" {
  description = "Hub gateway interface used for AWS. The on-prem tunnel uses interface 0."
  type        = number
  default     = 1
}

variable "enable_app_page" {
  description = "Run a tiny web page on the DNS server (port 80, private networks only) and add an app record, so the dashboard can show which machine answered."
  type        = bool
  default     = false
}
