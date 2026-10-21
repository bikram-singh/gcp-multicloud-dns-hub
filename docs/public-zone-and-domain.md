# Public zone and the real domain (gcpcloudhub.in)

The public zone is what makes the split-horizon demo possible: the same name returns a private IP inside the VPCs and a different answer on the internet. This page covers finding or creating the zone and fixing delegation.

## Step 1: See what the internet sees today

Run these from any machine with `dig` (Cloud Shell works).

```bash
# Who does the registry say is authoritative?
dig NS gcpcloudhub.in +trace

# Does the domain resolve at all through a public resolver?
dig SOA gcpcloudhub.in @8.8.8.8

# Same query with DNSSEC validation switched off (+cd)
dig SOA gcpcloudhub.in @8.8.8.8 +cd

# Is a DS record published at the registry?
dig DS gcpcloudhub.in @8.8.8.8
```

How to read the results:

| Result | Likely cause |
|---|---|
| SOA works with `+cd` but returns SERVFAIL without it | **DNSSEC mismatch.** A DS record is published at the registrar but the zone is not signed (or signed with different keys). Remove the DS record at the registrar, or enable DNSSEC on the zone and publish its DS. |
| The delegated nameservers answer `REFUSED` or `SERVFAIL` when queried directly (`dig SOA gcpcloudhub.in @<one of the NS>`) | **Lame delegation.** The registrar points at Cloud DNS nameservers, but no zone for the domain exists on that nameserver set. |
| Nameservers answer correctly | The problem is elsewhere (cache, typo in a record). |

## Step 2: Look for an existing Cloud DNS zone

If the registrar already points at Cloud DNS nameservers, the zone may exist in another project of your organization.

```bash
# Search the whole organization (needs the Cloud Asset API and roles/cloudasset.viewer)
gcloud asset search-all-resources \
  --scope=organizations/<ORG_ID> \
  --asset-types=dns.googleapis.com/ManagedZone \
  --query="gcpcloudhub" \
  --format="table(name,project,displayName)"

# Fallback: loop over projects you can see
for p in $(gcloud projects list --format='value(projectId)'); do
  gcloud dns managed-zones list --project="$p" --filter="dnsName=gcpcloudhub.in." \
    --format="value(name,visibility)" 2>/dev/null | sed "s|^|$p  |"
done
```

Compare the nameservers on any zone you find (`gcloud dns managed-zones describe <zone> --project=<p> --format='value(nameServers)'`) with the ones from `dig NS gcpcloudhub.in +trace`.

## Step 3: Pick one option in `terraform.tfvars`

**Option A: no usable zone exists.** Create it here.

```hcl
create_public_zone = true
```

After `terraform apply`, take the four values from the `public_zone_name_servers` output and set them as the domain's nameservers at the registrar. If a stale DS record exists at the registrar, delete it (or enable DNSSEC in Terraform with `enable_dnssec = true` and publish the DS record that Cloud DNS shows for the zone).

**Option B: a public zone already exists.** Reuse it and let Terraform only add the demo records.

```hcl
existing_public_zone_name = "<zone name>"
public_zone_project       = "<project that holds it>"
```

The identity running Terraform needs `roles/dns.admin` (or record-set edit rights) on that project.

**Option C: skip it for now.** Leave all three settings out. Everything else in the lab works; only the split-horizon demo is missing.

Before changing nameservers on a domain that has any live records (MX for email, for example), export them first:

```bash
gcloud dns record-sets list --zone=<zone> --project=<project>
```

## Step 4: Check the split-horizon demo

The demo record is `app1.gcp.gcpcloudhub.in`:

| Where you ask | Expected answer |
|---|---|
| A VM inside the hub or a spoke (uses the private zone) | `10.10.0.50` |
| The internet, through any public resolver | `203.0.113.10` (a documentation-only address, so it is not reachable, which is fine for a demo) |

To test the public side before the registrar change has propagated, ask one of the zone's own nameservers directly:

```bash
dig +short app1.gcp.gcpcloudhub.in @<one of the public_zone_name_servers>
```

## Rules

- Create private zones only at the subdomain level (`gcp.gcpcloudhub.in`), never at the apex. An apex private zone hides the whole public domain from the VPCs.
- Never put private IPs in the public zone.
