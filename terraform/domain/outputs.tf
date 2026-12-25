output "name_servers" {
  description = "Set these as the domain's nameservers at the registrar (Hostinger) when you switch."
  value       = google_dns_managed_zone.public.name_servers
}

output "zone_name" {
  value = google_dns_managed_zone.public.name
}
