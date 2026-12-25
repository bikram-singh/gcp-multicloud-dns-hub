# Simulated on-prem: BIND9 over HA VPN

There is no real data center, so the lab builds one inside the same project:

| Piece | Detail |
|---|---|
| `onprem-vpc` | Separate VPC, subnet `10.40.1.0/24`, not peered with the hub |
| `onprem-dns` | e2-micro running BIND9 at `10.40.1.10`, authoritative for `onprem.gcpcloudhub.in` |
| HA VPN + BGP | Hub router `hub-vpn-router` (ASN 64514) and `onprem-vpc-router` (ASN 64515) |
| Hub forwarding zone | `fwd-onprem` sends `onprem.gcpcloudhub.in` to `10.40.1.10` |

Why a VPN and not VPC peering: Cloud DNS outbound forwarding cannot traverse VPC Network Peering. The hub router also advertises `35.199.192.0/19` (the range Cloud DNS forwards from) so replies find their way back.

## Deploy

```hcl
# terraform.tfvars
enable_onprem      = true
onprem_vpn_tunnels = 1    # 2 = full HA and a failover demo (double the VPN cost)
```

```bash
terraform plan -out tfplan
terraform apply tfplan
```

The VPN takes a few minutes to establish and BIND takes a minute or two after boot.

## Check the VPN

```bash
gcloud compute vpn-tunnels list --format="table(name,status,detailedStatus)"   # ESTABLISHED
gcloud compute routers get-status hub-vpn-router --region=asia-south1 \
  --format="value(result.bgpPeerStatus[].name,result.bgpPeerStatus[].state)"   # Established
```

## Tests

| From | Command | Expected |
|---|---|---|
| on-prem VM | `dig +short @127.0.0.1 db.onprem.gcpcloudhub.in` | `10.40.1.20` (answered locally) |
| on-prem VM | `dig +short @127.0.0.1 app1.gcp.gcpcloudhub.in` | `10.10.0.50` (forwarded to the hub over the VPN) |
| hub VM | `dig +short db.onprem.gcpcloudhub.in` | `10.40.1.20` (hub forwarding zone to BIND) |
| prod spoke VM | `dig +short erp.onprem.gcpcloudhub.in` | `10.40.1.21` (peering, then forwarding) |

On the on-prem VM always query `@127.0.0.1`: its default resolver is the Google metadata server, which would answer the public `gcp.gcpcloudhub.in` zone instead of BIND.

## Failure test (optional)

Delete or disable the tunnels (or set `onprem_vpn_tunnels` down) and repeat the hub and spoke tests: the on-prem names stop resolving while GCP names keep working. With 2 tunnels, take down one and show that DNS keeps working.

## Cost and teardown

The VPN bills per tunnel-hour (about $0.05 each). Destroy the on-prem simulation after each session:

```bash
terraform apply -var enable_onprem=false
```

This also removes the `fwd-onprem` forwarding zone.

## Lab note: why there is a DNS proxy VM in the hub

The simulated on-prem is itself a Google Cloud VPC. Every VPC has a built-in return
path for `35.199.192.0/19` (the Cloud DNS forwarding source range) that points at its
own Cloud DNS, so BIND's replies never enter the VPN tunnel. Observed symptom: queries
reach BIND and BIND answers (visible with `tcpdump`), but the hub gets `SERVFAIL`.

A real data center, AWS or Azure does not have this built-in path, so those forward
directly to their DNS servers. For the simulation, the hub forwarding zone `fwd-onprem`
targets a small proxy VM (`hub-dns-proxy`, `10.10.0.60`) inside the hub VPC. The proxy
forwards `onprem.gcpcloudhub.in` to BIND over the VPN using its own `10.10.x.x` source.

Query path: VM -> hub Cloud DNS -> `fwd-onprem` -> `hub-dns-proxy` -> VPN -> `onprem-dns`.
