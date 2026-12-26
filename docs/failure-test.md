# Failure test: what happens when one spoke loses its route to the hub

The question: if the network path to one environment breaks, does DNS break everywhere, or only for that environment's names?

## What we broke

The BGP session between the hub's Cloud Router (`hub-vpn-router-azure`) and Azure, and nothing else. The IPsec tunnel `hub-to-azure-0` stayed up, but without BGP the hub no longer learns the route to the Azure network (10.30.0.0/16), so the hub's `fwd-azure` forwarding zone cannot reach the DNS server at 10.30.1.10.

```
gcloud compute routers update-bgp-peer hub-vpn-router-azure --peer-name=hub-azure-peer-0 --region=asia-south1 --project=<PROJECT_ID> --no-enabled
```

Then ask for names from the hub VM, using a short timeout so a failure shows quickly. One name is `fresh<random>.azure`, a name nobody has asked for, so the answer cannot come from cache.

## Result while broken

![BGP off, Azure names fail](snapshots/failure-test/01-bgp-off-azure-names-fail.png)

| Name | Result |
|---|---|
| `app1.gcp` | answered, 10.10.0.50 |
| `db.onprem` | answered, 10.40.1.20 |
| `web.aws` | answered, 10.20.1.20 |
| `web.azure` | no answer within 3 seconds |
| `fresh<random>.azure` | no answer within 3 seconds |

- The tunnel still reports `ESTABLISHED` while the BGP session is `Disabled`. A green tunnel does not mean the routes are there, so alert on the BGP session as well as the tunnel.
- The failure stays inside the Azure namespace. GCP, AWS and on-prem names keep resolving, because each namespace is forwarded to its own server and the hub holds no shared state between them.
- `web.azure` had been resolved earlier and still failed, so in this lab cache did not hide the outage. With a longer record TTL a resolver may serve the old answer until it expires, so treat caching as luck, not as a plan.
- Within the 3 second test window the client sees silence. A normal resolver would retry and eventually report `SERVFAIL`.

## Restore

```
gcloud compute routers update-bgp-peer hub-vpn-router-azure --peer-name=hub-azure-peer-0 --region=asia-south1 --project=<PROJECT_ID> --enabled
```

![BGP on, everything resolves](snapshots/failure-test/02-bgp-on-restored.png)

About a minute later BGP is `Established` again with 1 learned route, `web.azure` returns 10.30.1.20, and the fresh name returns `NXDOMAIN`. That is the correct answer for a name that does not exist, and it proves Azure's DNS server answered it. The change was made with `gcloud`, and the peer's `enable = true` in Terraform matches the restored state, so there is no drift.

## What this suggests for production

- Run two tunnels per gateway (HA VPN's 99.99% design) so one BGP session loss does not remove the route.
- Run two DNS servers per environment and list both as forwarding targets.
- Monitor BGP session state and DNS forwarding failures, not just tunnel status. Query logging in Cloud DNS shows the failing names.
