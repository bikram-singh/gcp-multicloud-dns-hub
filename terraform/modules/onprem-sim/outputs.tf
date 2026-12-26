output "dns_server_ip" {
  description = "Internal IP of the simulated on-prem DNS server (the hub forwards onprem.<domain> here)."
  value       = var.dns_vm_ip
}

output "network_id" {
  value = google_compute_network.onprem.id
}

output "ssh_command" {
  description = "SSH into the on-prem DNS server through IAP."
  value       = "gcloud compute ssh ${google_compute_instance.dns.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap"
}

output "vpn_status_command" {
  description = "Shows whether the VPN tunnels are established."
  value       = "gcloud compute vpn-tunnels list --project=${var.project_id} --format='table(name,status,detailedStatus)'"
}

output "proxy_ssh_command" {
  description = "SSH into the hub DNS proxy VM through IAP."
  value       = "gcloud compute ssh hub-dns-proxy --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap"
}

output "hub_ha_vpn_gateway_id" {
  description = "ID of the hub HA VPN gateway (shared with the AWS VPN)."
  value       = google_compute_ha_vpn_gateway.hub.id
}

output "hub_ha_vpn_gateway_ips" {
  description = "Public IPs of the hub HA VPN gateway interfaces."
  value       = [for i in google_compute_ha_vpn_gateway.hub.vpn_interfaces : i.ip_address]
}
