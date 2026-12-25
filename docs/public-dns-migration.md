# Moving gcpcloudhub.in to Cloud DNS (public DNS for the whole domain)

Hostinger cannot add NS records for a subdomain, so `gcp.gcpcloudhub.in` cannot be delegated from there. The working route is to let Cloud DNS answer public DNS for the whole domain. Hostinger stays the registrar; only the nameservers change.

The permanent zone lives in its own Terraform folder (`terraform/domain`) with its own state and `prevent_destroy`, so destroying the lab never touches it.

## Before you start

1. Export the Hostinger zone (hPanel, DNS records, Export) and keep the file as the backup.
2. Hostinger, DNSSEC tab: it must be **off**. A leftover DS record breaks resolution after the switch.
3. Pick a stable project for the zone (not the lab project).
4. Compare `terraform/domain/records.tf` with the export. Every record must be there.

## Steps

**1. Create the zone and records (nothing public changes yet)**

```bash
cd terraform/domain
cp terraform.tfvars.example terraform.tfvars   # set project_id
terraform init
terraform apply
terraform output name_servers
```

**2. Verify record by record against Hostinger**

```bash
bash scripts/verify-domain-migration.sh <one of the four name servers>
```

Every line must say `PASS`. Fix `records.tf` for any `DIFF` and apply again. Hidden parking records (apex A, www) show up here.

**3. Switch the nameservers**

Hostinger, DNS / Nameservers, Change Nameservers, custom nameservers: enter the four Cloud DNS names. Keep the Hostinger zone as it is.

**4. Watch**

Open the sites and send a test mail. Both providers serve identical answers while the change spreads (up to 24 to 48 hours for some resolvers).

**5. Rollback**

Set the nameservers back to `artemis.dns-parking.com` and `hermes.dns-parking.com`. The old zone was never touched.

## Delegating gcp.gcpcloudhub.in to the lab

Once the lab is deployed, put its `public_zone_name_servers` output into `gcp_delegation_nameservers` in `terraform/domain/terraform.tfvars` and apply. Cloud DNS allows NS records for subdomains, so the delegation works.

Empty that variable and apply again **before destroying the lab**. A delegation that points at a deleted zone makes every lookup under `gcp.gcpcloudhub.in` fail.

## Check

```bash
dig NS gcpcloudhub.in +short
dig NS gcp.gcpcloudhub.in +short
dig +short app1.gcp.gcpcloudhub.in @8.8.8.8     # 203.0.113.10
```
