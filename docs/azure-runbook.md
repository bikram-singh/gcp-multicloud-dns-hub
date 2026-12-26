# Azure spoke runbook

The Azure spoke adds a fourth environment to the hub: a VNet, a BIND9 DNS server for `azure.gcpcloudhub.in`, and a Site-to-Site VPN with BGP to the GCP hub. It is built by `terraform/modules/azure-spoke` and switched on with `enable_azure = true` in `terraform/envs/lab`.

## Design

| Item | Value |
|---|---|
| Region | Central India (`centralindia`, has availability zones) |
| VNet | 10.30.0.0/16, DNS subnet 10.30.1.0/24, GatewaySubnet 10.30.255.0/27 |
| DNS server | Ubuntu 24.04 VM `azure-dns` at 10.30.1.10 running BIND9. Size `Standard_B1s` by default; the lab ran on `Standard_B2s_v2` (see notes) |
| Zone | `azure.gcpcloudhub.in` (web 10.30.1.20, api 10.30.1.21), forwards `gcp.`, `aws.`, `onprem.` to the hub at 10.10.0.3 |
| VPN gateway | `VpnGw1AZ`, route-based, active-passive, BGP, ASN 65010 |
| Hub side | Cloud Router `hub-vpn-router-azure`, ASN 64518, tunnel `hub-to-azure-0` |
| BGP addresses | 169.254.21.0/30 (Azure .1, hub .2), inside Azure's APIPA range |
| Access to the VM | `az vm run-command`, no SSH, no inbound rule from the internet |

The hub's `fwd-azure` forwarding zone sends `azure.gcpcloudhub.in.` to 10.30.1.10, and the spokes already peer that name to the hub.

## Notes that matter

- **New Azure VPN gateways must use an AZ SKU.** Microsoft stopped allowing new `VpnGw1-5` gateways in 2025, so the module uses `VpnGw1AZ` (BGP needs VpnGw1AZ or higher; the Basic SKU has no BGP).
- **APIPA for BGP.** Cloud Router BGP addresses are link-local, so the Azure gateway uses a custom APIPA address from 169.254.21.0 to 169.254.22.255. With APIPA, Azure does not start the BGP session; the hub's Cloud Router does.
- **Shared hub gateway.** The default GCP quota is 2 HA VPN gateways per region, so Azure shares `hub-ha-vpn` with on-prem (both on interface 0, with different peer IPs). AWS uses interface 1. `enable_azure` therefore needs `enable_onprem = true`.
- **One tunnel.** Azure shows an active-passive gateway and GCP shows a "not redundant" notice. That is expected in the lab; production uses an active-active gateway with two tunnels.
- **No proxy VM needed.** As with AWS, a real cloud network has no built-in path for Cloud DNS's forwarding range, so `fwd-azure` points straight at the DNS VM.
- **Creating the gateway takes 30 to 45 minutes** (it took 26 minutes in the lab run).
- **VM size capacity.** Azure can refuse a size in a region (`SkuNotAvailable`, as `Standard_B1s` was in Central India). Find a size that is open with `az vm list-skus --location centralindia --resource-type virtualMachines --size Standard_B2 -o table`, then set `azure_vm_size` in `terraform.tfvars`. Sizes ending `_v2` need the Gen2 image, which the module uses.
- **Provider registration.** The module sets `skip_provider_registration = true`, because registering about 50 Azure resource providers at once fails from Cloud Shell. Register the two it needs once: `az provider register --namespace Microsoft.Network --wait` and `az provider register --namespace Microsoft.Compute --wait`.
- **`az` in Cloud Shell.** If `az` is missing, install it in a virtualenv: `python3 -m venv ~/azcli && ~/azcli/bin/pip install -q azure-cli`, then add `~/azcli/bin` to `PATH`.
- **Cloud Shell restarts.** Terraform contacts every provider on each plan, so the AWS keys (and the `az login`) must be loaded again after a restart, even for Azure-only changes.

## Cost

The VPN gateway bills by the hour while it exists, and so does the VM. Check the current `VpnGw1AZ` price in the Azure pricing calculator. The lab's few hours of gateway time are covered by the free credit. Destroy the spoke after use (see Teardown).

## Deploy

1. Log in to Azure in Cloud Shell: `az login --use-device-code`, then `az account set --subscription <ID>`, and register Network and Compute (see notes).
2. Add `enable_azure = true` and `azure_subscription_id = "<ID>"` to `terraform/envs/lab/terraform.tfvars` (once).
3. `terraform plan -out tfplan && terraform apply tfplan`.

## Test

```
gcloud compute vpn-tunnels describe hub-to-azure-0 --project=<PROJECT_ID> --region=asia-south1 --format='value(status,detailedStatus)'
gcloud compute routers get-status hub-vpn-router-azure --project=<PROJECT_ID> --region=asia-south1 --format='yaml(result.bgpPeerStatus)'
az vm run-command invoke -g rg-dns-hub-lab -n azure-dns --command-id RunShellScript --scripts "dig @127.0.0.1 +short app1.gcp.gcpcloudhub.in" --query "value[0].message" -o tsv
```

Expected: tunnel `ESTABLISHED`, BGP `Established`, and the Azure VM resolves the GCP, AWS and on-prem names. From the hub, spokes and on-prem, `web.azure` returns 10.30.1.20 and `api.azure` returns 10.30.1.21.

Tested result: tunnel ESTABLISHED, BGP Established with 1 learned route, Azure connection Connected, and all six names (`app1.gcp`, `db.onprem`, `web.aws`, `api.aws`, `web.azure`, `api.azure`) resolve correctly from the Azure server, the GCP hub, spoke-prod and the on-prem server. Screenshots are in `docs/snapshots/azure/`.

## Teardown

Set `enable_azure = false` (or remove it) and apply, or run `terraform destroy`. Deleting the gateway also takes a while. Then confirm no `rg-dns-hub-lab` resource group remains: `az group list -o table`.
