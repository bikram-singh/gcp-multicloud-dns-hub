# Snapshots

Screenshots from the live lab, grouped by environment: gcp, onprem, aws, azure. Project IDs, billing details and private IPs of unrelated systems are blurred.

## AWS (GCP to AWS link)

| File | What it shows |
|---|---|
| 01-vpn-connection.png | AWS Site-to-Site VPN connection aws-to-gcp-hub |
| 02-aws-dns-instance.png | aws-dns EC2 instance (BIND9) running |
| 03-aws-test-output.png | Name resolution from the AWS server |
| 04-gcp-vpn-tunnel.png | GCP tunnel hub-to-aws-0 Established |
| 05-gcp-bgp.png | Cloud Routers with BGP session hub-aws-peer-0 |
| 06-gcp-fwd-aws-zone.png | Cloud DNS zones including the fwd-aws forwarding zone |
| 07-all-envs-test.png | Resolution of all four namespaces from hub, spoke-prod and on-prem |

## Azure (docs/snapshots/azure)

Azure console shots show the Azure side of the link. The GCP console shots are the GCP evidence for the same Azure link, so they are filed here too.

| File | What it shows |
|---|---|
| `01-azure-vpn-connection.png` | Azure connection `azure-to-gcp-hub`: Connected |
| `02-azure-dns-vm.png` | VM `azure-dns`: Running, private IP 10.30.1.10 |
| `03-azure-test-output.png` | Tunnel, BGP and DNS checks: all six names resolve from Azure, the hub, spoke-prod and on-prem |
| `04-gcp-vpn-tunnels.png` | All HA VPN tunnels Established, including `hub-to-azure-0` |
| `05-gcp-routers-bgp.png` | Cloud Router `hub-vpn-router-azure` with its BGP session up |
| `06-gcp-dns-zones.png` | Forwarding zone `fwd-azure` next to the other forwarding zones |

Single tunnel per gateway is a lab simplification. Production uses two.

| `aws/08-aws-matrix-test.png` | 4x4 matrix, asked from the AWS server: all six names (gcp, onprem, aws, azure) resolve correctly |

## Failure test (docs/snapshots/failure-test)

| File | What it shows |
|---|---|
| `01-bgp-off-azure-names-fail.png` | BGP to Azure switched off: tunnel still up, azure names fail, other names fine |
| `02-bgp-on-restored.png` | BGP back on: all names resolve again |

## One-URL dashboard

The dashboard VM asks only for names (`app.<env>.gcpcloudhub.in`) through the Cloud DNS hub, then opens the page behind each name. Each page is served by a real VM in that environment.

![All four environments reachable](dashboard/01-dashboard-all-green.png)

### Try a name: the hub finds the owner

An unknown name still proves the path: any answer, even NXDOMAIN, shows the hub asked the right owner.

![GCP](dashboard/02-try-a-name-gcp.png)
![AWS](dashboard/03-try-a-name-aws.png)
![Azure](dashboard/04-try-a-name-azure.png)
![On-prem](dashboard/05-try-a-name-onprem.png)

### Failure test: Azure down, then restored

Only the BGP session to Azure is disabled. The dashboard shows Azure as "No DNS answer" (3 of 4). After re-enabling BGP, all four are reachable again.

![Disable BGP to Azure](dashboard/06-azure-down-command.png)
![Azure down](dashboard/07-azure-down-dashboard.png)
![Re-enable BGP to Azure](dashboard/08-azure-restore-command.png)
![Azure restored](dashboard/09-azure-restored-dashboard.png)
