# AWS spoke: BIND9 over Site-to-Site VPN

| Piece | Detail |
|---|---|
| VPC | `aws-spoke-vpc`, `10.20.0.0/16`, one subnet `10.20.1.0/24` in `ap-south-1a` |
| `aws-dns` | t3.micro, Ubuntu 24.04, BIND9 at `10.20.1.10`, authoritative for `aws.gcpcloudhub.in` (`web` = 10.20.1.20, `api` = 10.20.1.21) |
| VPN | AWS virtual private gateway (ASN 64512) to the existing hub HA VPN gateway `hub-ha-vpn` (interface 1, shared with on-prem because the default quota is 2 HA VPN gateways per region) and a new router `hub-vpn-router-aws` (ASN 64516), BGP over `169.254.20.0/30` |
| Hub forwarding zone | `fwd-aws` sends `aws.gcpcloudhub.in` to `10.20.1.10` |
| Access | Session Manager (EC2 console, Connect). No SSH port is opened |

The AWS server forwards `gcp.`, `onprem.` and `azure.` names to the hub inbound forwarder `10.10.0.3`.
Unlike the simulated on-prem, AWS needs no DNS proxy: a real network has no built-in
return path for `35.199.192.0/19`, so the hub router's advertised route is honoured.

## Cost notes

- GCP: one HA VPN tunnel, about $0.05 per hour.
- AWS: one Site-to-Site VPN connection, about $0.05 per hour, plus a t3.micro and a public IPv4 address.
- No NAT gateway is used. A public IP on the server is only used to install BIND; no inbound rule opens it.
- AWS tunnel 2 is created by AWS but left unused, so the console shows it as down.

## Deploy

Credentials come from the environment. In Cloud Shell:

```bash
read -p "AWS Access key ID: " AWS_ACCESS_KEY_ID; read -s -p "AWS Secret access key: " AWS_SECRET_ACCESS_KEY; export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_DEFAULT_REGION=ap-south-1; echo " loaded"
```

```hcl
# terraform.tfvars
enable_aws = true
```

```bash
terraform init
terraform plan -out tfplan && terraform apply tfplan
```

## Tests

From any GCP VM: `dig +short web.aws.gcpcloudhub.in` returns `10.20.1.20`.
From the AWS server (Session Manager): `dig +short app1.gcp.gcpcloudhub.in` returns `10.10.0.50`.

## Teardown

`terraform apply -var enable_aws=false` removes the AWS resources and the AWS-side VPN on the GCP side.
Delete the IAM user and its access key in the AWS console when the lab ends.

## Known blockers seen in the lab

- **New AWS account experience blocks Site-to-Site VPN.** `ec2:CreateVpnGateway` and `ec2:CreateCustomerGateway` failed with an explicit deny from an AWS-managed service control policy. Upgrading from the Free to the Paid plan is a prerequisite but does **not** lift it. Site-to-Site VPN is on AWS's list of services unavailable until you choose **Settings > Projects > Actions > Explore advanced features** and activate them. Activation is irreversible, makes you the administrator of the AWS Organization, and removes the account's spend limit, so create an AWS Budget alert straight after. In the lab, credits ($100 Free Tier plus a $20 budget-setup credit) stayed intact after activation.
- **GCP quota.** The default limit is 2 HA VPN gateways per region, so the AWS VPN shares the hub gateway used by on-prem (`enable_aws` needs `enable_onprem`).
