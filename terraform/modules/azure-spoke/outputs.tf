output "dns_server_ip" {
  description = "Private IP of the Azure BIND9 server (the hub forwards azure.<domain> here)."
  value       = var.dns_vm_ip
}

output "vm_name" {
  value = azurerm_linux_virtual_machine.dns.name
}

output "resource_group" {
  value = azurerm_resource_group.this.name
}

output "gateway_public_ip" {
  description = "Public IP of the Azure VPN gateway (the peer of the hub tunnel)."
  value       = azurerm_public_ip.gateway.ip_address
}

output "vpn_status_command" {
  description = "Run this to check the GCP side of the VPN."
  value       = "gcloud compute vpn-tunnels describe hub-to-azure-0 --project=${var.project_id} --region=${var.region} --format='value(status,detailedStatus)'"
}
