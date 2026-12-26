# gcp-multicloud-dns-hub

Unified DNS across GCP, AWS, Azure and on-prem using Cloud DNS as the central hub. Terraform, GitHub Actions, split-horizon DNS, hands-on lab.

> **Status:** work in progress. Built and tested: the GCP hub and spokes (DNS peering, split-horizon, response policy, CI, public domain on Cloud DNS), the on-prem simulation, the AWS spoke and the Azure spoke, each over HA VPN with BGP. Next: the full 4x4 test, the tunnel-failure test and teardown.

## The problem

Workloads run in GCP, AWS, Azure and on-prem. Each has its own DNS system, yet a service in one place must be able to find a service in another by name.

## The design

One hub, with each environment authoritative for its own subdomain. Cloud DNS in GCP is the hub: it forwards queries out to the other environments and exposes inbound resolver IPs so they can query GCP. GCP spoke VPCs hold no records at all and resolve everything through the hub using DNS peering.

![Architecture: Cloud DNS as the hub for GCP, AWS, Azure and on-prem](docs/images/architecture.png)

| Environment | Network | Private zone | DNS server |
|---|---|---|---|
| GCP hub | 10.10.0.0/24 | `gcp.gcpcloudhub.in` | Cloud DNS |
| GCP spoke-prod | 10.10.10.0/24 | none (peers to hub) | Cloud DNS peering |
| GCP spoke-dev | 10.10.20.0/24 | none (peers to hub) | Cloud DNS peering |
| AWS | 10.20.0.0/16 | `aws.gcpcloudhub.in` | BIND9 on an EC2 instance (10.20.1.10) |
| Azure | 10.30.0.0/16 | `azure.gcpcloudhub.in` | BIND9 on an Ubuntu VM (10.30.1.10) |
| On-prem (simulated) | 10.40.1.0/24 | `onprem.gcpcloudhub.in` | BIND9 VM (10.40.1.10) |

**Rule:** private zones are created at the subdomain level, never at the apex `gcpcloudhub.in`. An apex private zone would shadow the public domain inside the VPCs.

## Cloud DNS building blocks used

| Capability | Purpose |
|---|---|
| Private managed zone | Internal records for GCP workloads |
| DNS peering zone | Spokes resolve through the hub, so there is one place to manage DNS |
| Forwarding zone (outbound) | Send queries for `aws.`, `azure.` and `onprem.` to their DNS servers |
| Inbound server policy | Gives other environments a resolver IP inside the hub VPC to query GCP names |
| Public zone | Split-horizon demo for the real domain |
| Response policy | Override answers for chosen names in every VPC (sinkhole demo) |
| DNS query logging | See every query and where it came from |

## Repository layout

```
.
├── README.md
├── docs/
│   ├── gcp-test-runbook.md          # tests T1 to T6 with expected output
│   └── public-zone-and-domain.md    # finding or creating the public zone, fixing delegation
├── scripts/
│   ├── test-dns.sh                  # resolve names and print PASS/FAIL
│   ├── bootstrap-gcp-cicd.sh        # one-time keyless CI setup (Workload Identity Federation)
│   └── teardown-check.sh            # list leftovers after destroy
├── .github/workflows/terraform.yml  # plan on PR, manual plan/apply/destroy on main
└── terraform/
    ├── modules/
    │   ├── gcp-hub/                 # VPC, private zone, inbound policy, forwarding zones, public records, test VM
    │   ├── gcp-spoke/               # spoke VPC, DNS peering zones, query logging, test VM
    │   └── dns-response-policy/     # response policy and rules
    └── envs/
        └── lab/                     # root module that wires everything together
```

The `onprem-sim` module (VPC, BIND9 VM, HA VPN with BGP, hub DNS proxy) and `aws-spoke` (VPC, BIND9, Site-to-Site VPN) are built; `azure-spoke` (VNet, BIND9, VPN gateway with BGP) are built and tested. Screenshots of each environment are in `docs/snapshots/`.

## Roadmap

| Phase | What | Status |
|---|---|---|
| 1 | Repo and Terraform skeleton | Done |
| 2 | GCP hub: VPC, private zone, inbound policy, forwarding zone support | Built |
| 2b | GCP spokes with DNS peering | Built |
| 2c | Public zone, delegation, split-horizon | Built, needs domain setup |
| 2d | Response policy and query logging | Built |
| 2e | CI/CD with GitHub Actions and Workload Identity Federation | Built |
| 3 | AWS spoke (see [docs/aws-runbook.md](docs/aws-runbook.md)) | Built and tested |
| 4 | Azure spoke (see [docs/azure-runbook.md](docs/azure-runbook.md)) | Built and tested |
| 5 | On-prem simulation (BIND9 + HA VPN), see [docs/onprem-runbook.md](docs/onprem-runbook.md) | Built and tested |
| 6 | VPN connectivity (HA VPN with BGP) | Done for on-prem, AWS and Azure |
| 7 | 4x4 resolution test matrix | Done (every environment resolves all four namespaces) |
| 8 | Failure testing (BGP to Azure down), see [docs/failure-test.md](docs/failure-test.md) | Done |
| 9 | One-URL dashboard, see [docs/dashboard-runbook.md](docs/dashboard-runbook.md) | Done |
| 10 | Teardown | Planned |

## Design notes

- **DNS peering, not VPC peering, for the spokes.** VPC Network Peering does not change name resolution, and Google documents that outbound DNS forwarding cannot traverse a VPC Network Peering connection. That is why the spokes use DNS peering zones.
- **The on-prem simulation will connect over HA VPN.** Because forwarding cannot cross VPC peering, the simulated on-prem network (BIND9) joins the hub through HA VPN with BGP, the same way AWS and Azure will. The hub's Cloud Router must advertise `35.199.192.0/19` (Cloud DNS's forwarding source range) so replies from the remote DNS server find their way back.
- **The apex domain stays where it is.** `gcpcloudhub.in` is hosted at Hostinger. Only `gcp.gcpcloudhub.in` is delegated to a Cloud DNS public zone, which is what the split-horizon demo needs. See [docs/public-zone-and-domain.md](docs/public-zone-and-domain.md).

## Quick start (GCP side)

Prerequisites: Terraform 1.6 or newer, the `gcloud` CLI, and a GCP project with billing enabled.

```bash
# 1. Authenticate
gcloud auth login
gcloud auth application-default login
gcloud config set project <PROJECT_ID>

# 2. Create the remote state bucket (one time)
gcloud storage buckets create gs://<PROJECT_ID>-tfstate --location=asia-south1 --uniform-bucket-level-access
gcloud storage buckets update gs://<PROJECT_ID>-tfstate --versioning

# 3. Configure Terraform
cd terraform/envs/lab
cp backend.tf.example backend.tf             # edit the bucket name
cp terraform.tfvars.example terraform.tfvars # edit project_id and pick a public zone option

# 4. Deploy
terraform init
terraform plan
terraform apply
```

Then follow [docs/gcp-test-runbook.md](docs/gcp-test-runbook.md). For the public zone and split-horizon part, see [docs/public-zone-and-domain.md](docs/public-zone-and-domain.md).

## CI/CD

GitHub Actions runs Terraform against GCP, AWS and Azure with **no stored keys**. Each cloud trusts a short-lived OIDC token from GitHub, limited to this repository.

- Pull requests that touch `terraform/` get a plan from **read-only** identities.
- Apply and destroy run only by hand from `main`, and only after a human approves the `lab-apply` environment.
- Logs of a public repository are public, so the workflow prints a short summary and masks account IDs and IPs.

One-time setup is in [docs/cicd-runbook.md](docs/cicd-runbook.md).

## Cost warning

These resources bill by the hour even when idle: VPN gateways and tunnels, Route 53 Resolver endpoints, Azure DNS Private Resolver, NAT gateways, and public IPs. The GCP side alone is cheap (three e2-micro VMs, three Cloud NAT gateways, a few DNS zones), but run `terraform destroy` after each session and `bash scripts/teardown-check.sh <PROJECT_ID>` to confirm nothing is left.

## Security

- No keys in the repo. State lives in a GCS bucket. `*.tfvars`, `backend.tf` and credential files are git-ignored.
- CI authenticates to GCP, AWS and Azure with OIDC, limited to this repository. Writes need an approval.
- Test VMs have no public IP and are reached through Identity-Aware Proxy.
- Delete any local AWS access keys when the lab ends.

## License

MIT (add a `LICENSE` file if you want to publish this under that license).
