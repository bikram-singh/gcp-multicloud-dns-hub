# Public zone and the real domain (gcpcloudhub.in)

The public zone is what makes the split-horizon demo possible: the same name returns a private IP inside the VPCs and a different answer on the internet.

> **Hostinger limitation:** the Hostinger DNS editor offers no NS record type, so the subdomain delegation below cannot be done there (Hostinger support confirmed it is not supported). To get public resolution, move the whole domain to Cloud DNS as described in [public-dns-migration.md](public-dns-migration.md). The lab itself works without it: query the public zone's name servers directly for the split-horizon demo.

`gcpcloudhub.in` is hosted at Hostinger. The steps below are the subdomain-delegation route, which works at any DNS provider that can add NS records for a subdomain (Hostinger cannot).

## Delegate only `gcp.gcpcloudhub.in` (needs a provider that allows subdomain NS records)

**1. Turn it on in `terraform.tfvars`**

```hcl
create_public_zone = true
public_zone_domain = "gcp.gcpcloudhub.in"
```

**2. Apply and read the nameservers**

```bash
terraform apply
terraform output public_zone_name_servers
```

You get four names such as `ns-cloud-a1.googledomains.com.`

**3. Add four NS records in the Hostinger DNS zone editor for `gcpcloudhub.in`**

| Field | Value |
|---|---|
| Type | NS |
| Name / Host | `gcp` |
| Points to / Value | one of the four nameservers (add one record per nameserver) |
| TTL | default or 3600 |

Notes:
- If the panel rejects the trailing dot, leave it off.
- There must be no other record named `gcp` (an A or CNAME record with the same name conflicts with NS records). Delete or rename it first.
- Menu names vary a little in the Hostinger panel. Look for the DNS zone or DNS records page of the domain.

**4. Verify delegation**

```bash
dig NS gcp.gcpcloudhub.in +short                      # the four Google nameservers
dig +short app1.gcp.gcpcloudhub.in @8.8.8.8            # 203.0.113.10 once delegation has propagated
dig +short app1.gcp.gcpcloudhub.in @<one of the four>  # works immediately, before propagation
```

## Check the split-horizon demo

The demo record is `app1.gcp.gcpcloudhub.in`:

| Where you ask | Expected answer |
|---|---|
| A VM inside the hub or a spoke (uses the private zone) | `10.10.0.50` |
| The internet, through any public resolver | `203.0.113.10` (a documentation-only address, so it is not reachable, which is fine for a demo) |

The private zone `gcp.gcpcloudhub.in` and the public zone with the same name are separate zones. Inside the VPCs the private one wins; everywhere else the public one answers.

## Other options

- **Reuse an existing Cloud DNS public zone.** Set `existing_public_zone_name` and `public_zone_project` in `terraform.tfvars`. The identity running Terraform needs `roles/dns.admin` on that project.
- **Move the whole domain to Cloud DNS.** Set `create_public_zone = true` without `public_zone_domain`, then change the nameservers at Hostinger. Only do this if you want Cloud DNS to host everything: Hostinger stops serving the domain, so recreate every record (website, MX, TXT) in Cloud DNS first.
- **Skip it.** Leave all of these settings out. Everything else in the lab works; only the split-horizon demo is missing.

## If lookups fail

```bash
dig NS gcp.gcpcloudhub.in +trace
dig SOA gcp.gcpcloudhub.in @<one of the four nameservers>
dig SOA gcp.gcpcloudhub.in @8.8.8.8 +cd     # compare with and without +cd
```

| Result | Likely cause |
|---|---|
| The four Google nameservers answer, but public resolvers return nothing | The NS records at Hostinger are missing, mistyped, or still propagating |
| `REFUSED` from a delegated nameserver | The public zone was not created, or its name does not match the delegated name |
| SOA works with `+cd` but returns SERVFAIL without it | A DNSSEC mismatch, usually a stale DS record at the registrar |

## Rules

- Create private zones only at the subdomain level (`gcp.gcpcloudhub.in`), never at the apex. An apex private zone hides the whole public domain from the VPCs.
- Never put private IPs in the public zone.
