variable "project_id" {
  description = "Stable project that will own the permanent public zone for the domain. Not the lab project."
  type        = string
}

variable "domain" {
  description = "The registered domain, without a trailing dot."
  type        = string
  default     = "gcpcloudhub.in"
}

variable "zone_name" {
  description = "Cloud DNS managed zone name."
  type        = string
  default     = "gcpcloudhub-in"
}

variable "gcp_delegation_nameservers" {
  description = <<-EOT
    Optional. Name servers of the lab's public zone for gcp.<domain>.
    When set, an NS record delegates gcp.<domain> to that zone.
    Leave empty until the lab is deployed, and empty it again BEFORE destroying the lab.
  EOT
  type        = list(string)
  default     = []
}
