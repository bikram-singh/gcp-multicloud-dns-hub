output "public_ip" {
  description = "Public IP address of the dashboard VM."
  value       = google_compute_address.dashboard.address
}

output "url" {
  description = "Where to open the dashboard (HTTP only)."
  value       = local.create_public_record ? "http://${trimsuffix(var.public_record_name, ".")}" : "http://${google_compute_address.dashboard.address}"
}

output "ip_url" {
  description = "The same page by IP address, which works before DNS for the public name has spread."
  value       = "http://${google_compute_address.dashboard.address}"
}

output "ssh_command" {
  description = "SSH into the dashboard VM through IAP."
  value       = "gcloud compute ssh ${var.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap"
}

output "internal_ip" {
  value = google_compute_instance.dashboard.network_interface[0].network_ip
}
