# GCP-side test runbook

Everything here runs inside GCP: one hub VPC and two spoke VPCs (`spoke-prod`, `spoke-dev`), each with a small test VM that has no public IP. Connect with IAP (the SSH commands are printed by `terraform output`).

| VM | Network | Resolves private names through |
|---|---|---|
| `dns-test-gcp` | `hub-vpc` | The private zone `gcp.gcpcloudhub.in`, directly |
| `dns-test-spoke-prod` | `spoke-prod` | DNS peering to the hub |
| `dns-test-spoke-dev` | `spoke-dev` | DNS peering to the hub |

The VMs install `dnsutils` at boot through Cloud NAT. Wait about two minutes after the first apply before testing, and check `which dig`.

## Before you test

```bash
cd terraform/envs/lab
terraform apply
terraform output
```

## T1: Private zone in the hub

On `dns-test-gcp`:

```bash
dig +short app1.gcp.gcpcloudhub.in     # expect 10.10.0.50
dig +short app2.gcp.gcpcloudhub.in     # expect 10.10.0.51
dig app1.gcp.gcpcloudhub.in | grep SERVER   # expect 169.254.169.254, the built-in Cloud DNS resolver
```

## T2: DNS peering from the spokes

On `dns-test-spoke-prod`, then again on `dns-test-spoke-dev`:

```bash
dig +short app1.gcp.gcpcloudhub.in     # expect 10.10.0.50
```

The spokes have no records of their own. The answer comes from the hub through the peering zones. In the console, open Network services, Cloud DNS, Zones and note the zone type "Peering" on the spoke zones.

## T3: Split-horizon (needs the public zone, see `public-zone-and-domain.md`)

```bash
# Inside a VPC (private view)
dig +short app1.gcp.gcpcloudhub.in                # expect 10.10.0.50

# The public view, asked from the same VM
dig +short app1.gcp.gcpcloudhub.in @8.8.8.8        # expect 203.0.113.10 once delegation works
dig +short app1.gcp.gcpcloudhub.in @<public NS>    # works before delegation, use any value from public_zone_name_servers
```

Same name, two answers. That is the screenshot for the article.

## T4: Response policy

On all three VMs:

```bash
dig +short evil.example.com            # expect 0.0.0.0
```

From your own laptop the name does not resolve (NXDOMAIN), so the sinkhole answer is clearly coming from the policy.

## T5: Query logging

In Logs Explorer:

```
resource.type="dns_query"
jsonPayload.queryName="app1.gcp.gcpcloudhub.in."
```

You should see queries from the hub and from both spokes, with the source network on each. Field names can differ slightly, so expand one log entry to see them.

## T6: Inbound forwarder address

```bash
gcloud compute addresses list --filter='purpose=DNS_RESOLVER' --format='value(address,subnetwork)'
```

One IP from `10.10.0.0/24` appears. This is the address AWS, Azure and on-prem will forward `gcp.gcpcloudhub.in` queries to.

## What cannot be tested yet

- **Inbound forwarding** needs a client on the other side of a VPN or Interconnect.
- **Outbound forwarding zones** need a DNS server in AWS, Azure or on-prem to forward to.

Both are covered when the other environments are added. The spokes already peer `aws.`, `azure.` and `onprem.gcpcloudhub.in` to the hub, so no spoke change is needed then.

## Screenshots for the article

1. `terraform apply` summary and `terraform output`
2. VPC networks list (hub plus two spokes)
3. Cloud DNS zones list showing private and peering zones
4. `dig` results from the hub, prod and dev VMs (T1 and T2)
5. Split-horizon: private and public answers side by side (T3)
6. Response policy sinkhole answer (T4)
7. Logs Explorer showing DNS queries (T5)
8. The inbound forwarder IP (T6)

## Cleanup

```bash
cd terraform/envs/lab && terraform destroy
bash scripts/teardown-check.sh <project-id>
```
