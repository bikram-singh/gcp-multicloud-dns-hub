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
