variable "project_id" {
  description = "GCP project of the lab."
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
  description = "Base domain (no trailing dot)."
  type        = string
}

variable "name" {
  description = "Name of the dashboard VM."
  type        = string
  default     = "hub-dashboard"
}

variable "network_name" {
  description = "Hub VPC name (the dashboard must sit in the hub so it uses the hub resolver and reaches AWS, Azure and on-prem over the VPN)."
  type        = string
}

variable "subnet_id" {
  description = "Hub subnet ID."
  type        = string
}

variable "allowed_source_ranges" {
  description = "Public IP ranges allowed to open the dashboard on port 80, for example your own address as x.x.x.x/32. Never 0.0.0.0/0."
  type        = list(string)

  validation {
    condition     = length(var.allowed_source_ranges) > 0 && !contains(var.allowed_source_ranges, "0.0.0.0/0")
    error_message = "Give at least one address range, and do not use 0.0.0.0/0. The dashboard has no login."
  }
}

variable "enabled_envs" {
  description = "Environments that exist in this lab run. The others show as not deployed."
  type        = list(string)
  default     = ["gcp", "aws", "azure", "onprem"]
}

variable "private_zone_name" {
  description = "Resource name of the private zone gcp.<domain>."
  type        = string
}

variable "private_zone_dns_name" {
  description = "DNS name of the private zone, with a trailing dot (gcp.<domain>.)."
  type        = string
}

variable "public_zone_name" {
  description = "Public zone for the dashboard address. Leave empty to skip the public record and use the IP address."
  type        = string
  default     = ""
}

variable "public_zone_project" {
  type    = string
  default = null
}

variable "public_record_name" {
  description = "Public name of the dashboard, with a trailing dot. It must sit inside the public zone."
  type        = string
  default     = ""
}
