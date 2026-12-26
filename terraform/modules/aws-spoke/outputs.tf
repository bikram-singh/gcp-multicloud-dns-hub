output "dns_server_ip" {
  description = "Private IP of the AWS BIND9 server (the hub forwards aws.<domain> here)."
  value       = var.dns_vm_ip
}

output "instance_id" {
  description = "EC2 instance ID. Connect with: EC2 console, select the instance, Connect, Session Manager."
  value       = aws_instance.dns.id
}

output "aws_tunnel_address" {
  description = "AWS tunnel 1 public IP (the peer of the hub tunnel)."
  value       = aws_vpn_connection.hub.tunnel1_address
}

output "vpn_status_command" {
  description = "Run this to check the GCP side of the VPN."
  value       = "gcloud compute vpn-tunnels describe hub-to-aws-0 --project=${var.project_id} --region=${var.region} --format='value(status,detailedStatus)'"
}
