output "network_id" {
  description = "Spoke VPC ID."
  value       = google_compute_network.spoke.id
}

output "network_name" {
  description = "Spoke VPC name."
  value       = google_compute_network.spoke.name
}

output "peering_zones" {
  description = "Names of the DNS peering zones in this spoke."
  value       = [for z in google_dns_managed_zone.peering : z.name]
}

output "test_vm_ssh_command" {
  description = "SSH into the spoke test VM through IAP."
  value       = var.create_test_vm ? "gcloud compute ssh dns-test-${var.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap" : ""
}
