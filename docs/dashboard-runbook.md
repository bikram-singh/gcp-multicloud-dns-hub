# One-URL dashboard

A single web page that shows the hub working: one name per environment, all answered through the same Cloud DNS hub.

The page runs on a small VM in the hub VPC. It knows no IP addresses. For each environment it asks the hub's resolver for a name, then opens that name over HTTP:

| Card | Name it asks for | Who answers the DNS question |
|---|---|---|
| GCP | `app.gcp.gcpcloudhub.in` | The hub's own private zone |
| AWS | `app.aws.gcpcloudhub.in` | The hub forwards to the BIND9 server in AWS |
| Azure | `app.azure.gcpcloudhub.in` | The hub forwards to the BIND9 server in Azure |
| On-prem | `app.onprem.gcpcloudhub.in` | The hub forwards (through the lab proxy) to BIND9 in the simulated on-prem |

Each `app.<env>` name points at the DNS server VM of that environment, which also runs a tiny web page. So "Hello from AWS" is served by a real EC2 instance, and the page shows its machine name, instance ID, size, zone and private IP, read from the cloud's own metadata service.

The page also has a **Try a name** box. A made-up name such as `fresh1234.aws.gcpcloudhub.in` returns NXDOMAIN, and that answer came from the AWS DNS server through the hub. Getting any answer proves the forwarding path.

## What gets built

- `hub-dashboard`: an e2-micro VM in the hub subnet, with a static public IP.
- A firewall rule that opens port 80 to the addresses in `dashboard_allowed_cidrs` only.
- A private record `app.gcp.gcpcloudhub.in` pointing at the dashboard VM, and a public record `dashboard.gcp.gcpcloudhub.in` pointing at its public IP (in the lab's public zone).
- A tiny page (Python standard library, port 80) on the AWS, Azure and on-prem DNS servers, a record `app` in each environment's zone, and a rule that allows port 80 from the hub network (`10.10.0.0/16`) only.

The AWS, Azure and on-prem DNS servers are rebuilt once when you turn this on, because their startup scripts change. Their private IPs stay the same.

## Security

- The page has no login, so it is open only to the IPs in `dashboard_allowed_cidrs`. Terraform refuses `0.0.0.0/0`.
- It is HTTP only. It shows lab data (private lab IPs, VM names), no secrets.
- The only program it starts is `dig`, with a fixed argument list and no shell, and only for names ending in one of the four lab domains.
- The pages on AWS, Azure and on-prem are reachable from the hub network only.
- If your home IP changes, update `dashboard_allowed_cidrs` and apply again.

## Turn it on

In `terraform/envs/lab/terraform.tfvars`:

```hcl
enable_dashboard        = true
dashboard_allowed_cidrs = ["YOUR.PUBLIC.IP.ADDRESS/32"]
```

Then run `terraform plan` and `terraform apply` as usual. The plan shows three DNS server replacements (AWS, Azure, on-prem) and the new dashboard resources. Everything is removed again by `terraform destroy`.

## Check it

Open the URL from the `dashboard_url` output (or `dashboard_ip_url`). All four cards should be green. From inside the lab you can also check by hand:

```bash
curl -s http://app.aws.gcpcloudhub.in/info
curl -s http://app.azure.gcpcloudhub.in/info
curl -s http://app.onprem.gcpcloudhub.in/info
```

## Failure demo

Disable only the BGP peer to Azure (see [failure-test.md](failure-test.md)) and press "Run the check again". The Azure card turns red ("No DNS answer"), and the other three stay green. Enable the peer again and the card recovers.

## Cost

The dashboard adds one e2-micro VM and one static IP, a few rupees per hour. The bigger cost is the lab itself (the VPN gateways), so run the dashboard session, take screenshots, then tear the lab down.
