output "gcp_private_zone" {
  value = module.gcp_hub.gcp_private_zone
}

output "public_zone_name_servers" {
  description = "Set these as the nameservers at your registrar (empty when no public zone is created here)."
  value       = module.gcp_hub.public_zone_name_servers
}

output "inbound_forwarder_lookup_command" {
  value = module.gcp_hub.inbound_forwarder_lookup_command
}

output "hub_test_vm_ssh_command" {
  value = module.gcp_hub.test_vm_ssh_command
}

output "spoke_test_vm_ssh_commands" {
  value = { for k, s in module.spoke : k => s.test_vm_ssh_command }
}

output "spoke_peering_zones" {
  value = { for k, s in module.spoke : k => s.peering_zones }
}

output "onprem_ssh_command" {
  value = var.enable_onprem ? module.onprem[0].ssh_command : ""
}

output "onprem_vpn_status_command" {
  value = var.enable_onprem ? module.onprem[0].vpn_status_command : ""
}

output "onprem_proxy_ssh_command" {
  description = "SSH into the hub DNS proxy VM."
  value       = var.enable_onprem ? module.onprem[0].proxy_ssh_command : ""
}

output "aws_instance_id" {
  description = "AWS DNS server instance ID (connect with Session Manager in the EC2 console)."
  value       = var.enable_aws ? module.aws[0].instance_id : ""
}

output "aws_vpn_status_command" {
  value = var.enable_aws ? module.aws[0].vpn_status_command : ""
}

output "azure_vm_name" {
  description = "Azure DNS server VM name (run commands on it with az vm run-command invoke)."
  value       = var.enable_azure ? module.azure[0].vm_name : ""
}

output "azure_resource_group" {
  value = var.enable_azure ? module.azure[0].resource_group : ""
}

output "azure_vpn_status_command" {
  value = var.enable_azure ? module.azure[0].vpn_status_command : ""
}

output "dashboard_url" {
  description = "Open this in your browser (HTTP only, restricted to dashboard_allowed_cidrs)."
  value       = var.enable_dashboard ? module.dashboard[0].url : ""
}

output "dashboard_ip_url" {
  description = "The same page by IP address."
  value       = var.enable_dashboard ? module.dashboard[0].ip_url : ""
}

output "dashboard_ssh_command" {
  value = var.enable_dashboard ? module.dashboard[0].ssh_command : ""
}
