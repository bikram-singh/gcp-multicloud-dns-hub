variable "project_id" {
  description = "GCP project that owns the response policy."
  type        = string
}

variable "name" {
  description = "Response policy name."
  type        = string
  default     = "dns-lab-response-policy"
}

variable "description" {
  description = "Response policy description."
  type        = string
  default     = "Overrides answers for selected names in the hub and spoke VPCs"
}

variable "network_ids" {
  description = "VPC network IDs the policy is attached to."
  type        = list(string)
}

variable "rules" {
  description = "Rules keyed by rule name. dns_name needs a trailing dot."
  type = map(object({
    dns_name = string
    type     = optional(string, "A")
    ttl      = optional(number, 300)
    rrdatas  = list(string)
  }))
  default = {}
}
