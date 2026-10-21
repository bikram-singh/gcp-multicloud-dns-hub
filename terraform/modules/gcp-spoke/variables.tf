variable "project_id" {
  description = "GCP project that hosts the spoke VPC."
  type        = string
}

variable "name" {
  description = "Short name of the spoke, for example spoke-prod. Used as the VPC name."
  type        = string
}

variable "region" {
  description = "Region for the spoke subnet, NAT and test VM."
  type        = string
  default     = "asia-south1"
}

variable "zone" {
  description = "Zone for the test VM."
  type        = string
  default     = "asia-south1-a"
}

variable "subnet_cidr" {
  description = "CIDR of the spoke subnet. Must not overlap with the hub or other spokes."
  type        = string
}

variable "hub_network_id" {
  description = "ID of the hub VPC. DNS queries for the peered domains are answered in the context of this network."
  type        = string
}

variable "peered_domains" {
  description = "Domains (each with a trailing dot) that this spoke resolves through the hub using DNS peering."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for d in var.peered_domains : endswith(d, ".")])
    error_message = "Every entry in peered_domains must end with a dot, for example gcp.gcpcloudhub.in."
  }
}

variable "enable_dns_logging" {
  description = "Log every DNS query made from this spoke to Cloud Logging."
  type        = bool
  default     = true
}

variable "create_test_vm" {
  description = "Create a small VM (no public IP) for running dig tests."
  type        = bool
  default     = true
}

variable "enable_nat" {
  description = "Create Cloud NAT so the test VM can install dnsutils."
  type        = bool
  default     = true
}
