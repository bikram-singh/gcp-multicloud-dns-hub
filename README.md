<div align="center">

# 🌐 gcp-multicloud-dns-hub

### One DNS to Resolve Them All: GCP · AWS · Azure · On-Prem

### Cloud DNS as the central hub · Terraform · HA VPN with BGP · Split-horizon · Keyless CI/CD

[![Terraform](https://img.shields.io/badge/Terraform-844FBA?logo=terraform&logoColor=white)](https://www.terraform.io)
[![Google Cloud DNS](https://img.shields.io/badge/Google%20Cloud%20DNS-Hub-4285F4?logo=googlecloud&logoColor=white)](https://cloud.google.com/dns)
[![AWS](https://img.shields.io/badge/AWS-Spoke-FF9900?logo=amazonwebservices&logoColor=white)](https://aws.amazon.com)
[![Azure](https://img.shields.io/badge/Azure-Spoke-0078D4?logo=microsoftazure&logoColor=white)](https://azure.microsoft.com)
[![BIND9](https://img.shields.io/badge/BIND9-On--prem%20%2B%20AWS%20%2B%20Azure-2F7F4F)](https://www.isc.org/bind/)
[![HA VPN](https://img.shields.io/badge/HA%20VPN-IPsec%20IKEv2%20%2B%20BGP-34A853?logo=googlecloud&logoColor=white)](https://cloud.google.com/network-connectivity/docs/vpn/concepts/overview)
[![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)](https://github.com/features/actions)
[![OIDC](https://img.shields.io/badge/Auth-Keyless%20OIDC%20on%20all%203%20clouds-FF6D00)](#-cicd-keyless-on-three-clouds)
[![DNS tests](https://img.shields.io/badge/4x4%20DNS%20matrix-16%2F16%20pass-brightgreen)](#-the-4x4-test-matrix)
[![Failure test](https://img.shields.io/badge/Failure%20test-passed-brightgreen)](#-failure-test-what-happens-when-a-cloud-goes-down)

![Cloud DNS as the hub for GCP, AWS, Azure and on-prem](docs/images/architecture.png)

</div>

---

*A hands-on answer to a real interview question: **how do you manage DNS across GCP, AWS, Azure and an on-prem data center, with one common DNS?** Cloud DNS in GCP is the hub. Every environment asks it, and it knows who owns which name. Everything is built with Terraform on real clouds, tested from every side, and proved with screenshots.*

---

## 📋 Table of Contents

- [🎯 The Problem](#-the-problem)
- [💡 The Answer in 60 Seconds](#-the-answer-in-60-seconds)
- [🧭 Architecture](#-architecture)
- [🗺️ Who Owns Which Name](#️-who-owns-which-name)
- [🔀 How a Query Travels](#-how-a-query-travels)
- [🧱 Cloud DNS Building Blocks Used](#-cloud-dns-building-blocks-used)
- [🏗️ What Was Built](#️-what-was-built)
- [✅ The 4x4 Test Matrix](#-the-4x4-test-matrix)
- [💥 Failure Test: What Happens When a Cloud Goes Down](#-failure-test-what-happens-when-a-cloud-goes-down)
- [📺 One-URL Dashboard](#-one-url-dashboard)
- [🔁 CI/CD: Keyless on Three Clouds](#-cicd-keyless-on-three-clouds)
- [🧠 What I Found Along the Way](#-what-i-found-along-the-way)
- [🔐 Security](#-security)
- [💰 Cost](#-cost)
- [🚀 Reproduce It](#-reproduce-it)
- [🧹 Teardown](#-teardown)
- [🚧 Known Limitations](#-known-limitations)
- [📖 Glossary](#-glossary)
- [📸 Screenshots](#-screenshots)
- [📁 Repository Layout](#-repository-layout)

---

## 🎯 The Problem

A company runs workloads in **GCP, AWS, Azure and an on-prem data center**. Each place has its own DNS system. A server in one place cannot find a server in another place by name, and nobody owns the whole picture.

The goal: **one common DNS.** Any server, anywhere, can resolve any name, and there is one place to look when something breaks.

| Without a hub | With Cloud DNS as the hub |
|---|---|
| Four DNS systems that do not know each other | Every environment asks one hub |
| Hard-coded IPs and hosts files | Names that resolve the same way everywhere |
| Each team fixes its own DNS | Each team still owns its own subdomain, the hub only routes |
| Nobody can say where a query went | One place to log, test and debug |

---

## 💡 The Answer in 60 Seconds

1. **One domain, one subdomain per environment.** `gcp.`, `aws.`, `azure.` and `onprem.` under `gcpcloudhub.in`. Each environment is the authority for its own subdomain.
2. **Cloud DNS in GCP is the hub.** It holds the `gcp.` private zone and has one **forwarding zone** for each other environment ("for names under `aws.`, ask this server").
3. **Other environments ask the hub through an inbound resolver address** (`10.10.0.3`), so a server in AWS can resolve a GCP name.
4. **GCP spokes hold no records.** They use **DNS peering**, so there is one place to manage DNS.
5. **The network underneath is HA VPN with BGP.** DNS forwarding to private IPs needs a real path, and BGP removes hand-written routes.
6. **Public and private answers are different on purpose** (split-horizon), and a **response policy** acts as a small DNS firewall.

Every environment asks the hub, and the hub knows who owns which subdomain.

---

## 🧭 Architecture

![Architecture](docs/images/architecture.png)

| Environment | Network | Private zone | DNS server |
|---|---|---|---|
| **GCP hub** | `hub-vpc` 10.10.0.0/24 (asia-south1) | `gcp.gcpcloudhub.in` | Cloud DNS |
| GCP spoke-prod | 10.10.10.0/24 | none (peers to the hub) | Cloud DNS peering |
| GCP spoke-dev | 10.10.20.0/24 | none (peers to the hub) | Cloud DNS peering |
| **AWS** | 10.20.0.0/16 (ap-south-1) | `aws.gcpcloudhub.in` | BIND9 on an EC2 instance, 10.20.1.10 |
| **Azure** | 10.30.0.0/16 (centralindia) | `azure.gcpcloudhub.in` | BIND9 on an Ubuntu VM, 10.30.1.10 |
| **On-prem (simulated)** | `onprem-vpc` 10.40.1.0/24 | `onprem.gcpcloudhub.in` | BIND9 VM, 10.40.1.10 |

**Rule:** private zones sit at the **subdomain** level, never at the apex `gcpcloudhub.in`. An apex private zone would hide the public domain inside the VPCs.

### How the three clouds connect

| Link | Tunnel | BGP (hub ASN to remote ASN) | Hub gateway interface |
|---|---|---|---|
| Hub to on-prem | IPsec IKEv2 | 64514 to 64515 | 0 |
| Hub to AWS | IPsec IKEv2 | 64516 to 64512 | 1 |
| Hub to Azure | IPsec IKEv2 | 64518 to 65010 | 0 |

The hub advertises `10.10.0.0/24` and **`35.199.192.0/19`**, the range Cloud DNS forwards queries from. Without that second route, the remote DNS server answers but the reply cannot find its way back.

---

## 🗺️ Who Owns Which Name

| Namespace | Owner | Example |
|---|---|---|
| `gcp.gcpcloudhub.in` | Cloud DNS private zone (the hub) | `app1.gcp` = 10.10.0.50 |
| `aws.gcpcloudhub.in` | BIND9 on an AWS EC2 instance | `web.aws` = 10.20.1.20, `api.aws` = 10.20.1.21 |
| `azure.gcpcloudhub.in` | BIND9 on an Azure VM | `web.azure` = 10.30.1.20, `api.azure` = 10.30.1.21 |
| `onprem.gcpcloudhub.in` | BIND9 on the simulated data-center VM | `db.onprem` = 10.40.1.20, `erp.onprem` = 10.40.1.21 |

The public side lives in a permanent Cloud DNS project. The registrar (Hostinger) points the domain at Cloud DNS, and `gcp.` is delegated to the lab's public zone. That is what makes split-horizon possible: `app1.gcp.gcpcloudhub.in` answers **10.10.0.50 inside the VPCs** and a **public address from the internet**. Details: [docs/public-zone-and-domain.md](docs/public-zone-and-domain.md) and [docs/public-dns-migration.md](docs/public-dns-migration.md).

---

## 🔀 How a Query Travels

```mermaid
flowchart LR
    subgraph GCP["GCP"]
        S["Spoke VM<br/>spoke-prod or spoke-dev"]
        H["Cloud DNS hub<br/>private zone gcp.<br/>forwarding zones<br/>inbound resolver 10.10.0.3"]
    end
    subgraph AWS["AWS"]
        A["BIND9<br/>aws."]
    end
    subgraph AZ["Azure"]
        Z["BIND9<br/>azure."]
    end
    subgraph OP["On-prem"]
        O["BIND9<br/>onprem."]
    end
    S -- "1 peering zone" --> H
    H -- "2 gcp. answered here" --> S
    H -- "fwd-aws over VPN" --> A
    H -- "fwd-azure over VPN" --> Z
    H -- "fwd-onprem over VPN" --> O
    A -- "gcp. onprem. azure. go to the hub" --> H
    Z -- "gcp. aws. onprem. go to the hub" --> H
    O -- "gcp. aws. azure. go to the hub" --> H
```

| Question asked | Path |
|---|---|
| **GCP name from a spoke** | The spoke's resolver, the peering zone, then the hub's private zone answers |
| **AWS, Azure or on-prem name from a spoke or the hub** | The peering zone, the hub's forwarding zone, the VPN, then the remote BIND9 answers |
| **GCP name from AWS, Azure or on-prem** | The remote BIND9 forwards to the hub's `10.10.0.3` over the VPN, and the hub answers from its private zone |
| **A name in a third environment** (for example `web.azure` asked from AWS) | AWS BIND9, the hub, the Azure tunnel, Azure BIND9 |

---

## 🧱 Cloud DNS Building Blocks Used

| Capability | Purpose | Zone or policy name |
|---|---|---|
| **Private managed zone** | Internal records for GCP workloads | `gcp.gcpcloudhub.in` |
| **DNS peering zone** | Spokes resolve through the hub, so there is one place to manage DNS | `peer-spoke-*` |
| **Forwarding zone (outbound)** | Send queries for `aws.`, `azure.` and `onprem.` to their DNS servers | `fwd-aws`, `fwd-azure`, `fwd-onprem` |
| **Inbound server policy** | Gives other environments a resolver IP inside the hub VPC | `hub-vpc-inbound-policy` (10.10.0.3) |
| **Public zone** | Split-horizon for the real domain | `gcpcloudhub.in`, `gcp.` delegated |
| **Response policy** | Overrides answers in every VPC (sinkhole demo: `evil.example.com` returns `0.0.0.0`) | `dns-lab-response-policy` |
| **DNS query logging** | See every query and where it came from (`resource.type="dns_query"` in Logs Explorer) | on hub and spokes |

---

## 🏗️ What Was Built

Everything is Terraform, in one root module that wires the pieces together.

| Part | What it creates |
|---|---|
| **GCP hub** (`gcp-hub`) | `hub-vpc`, private zone, inbound server policy, forwarding zones, public records, test VM, Cloud NAT |
| **GCP spokes** (`gcp-spoke`) | `spoke-prod` and `spoke-dev`, DNS peering zones, query logging, test VMs |
| **Response policy** (`dns-response-policy`) | The sinkhole rule |
| **On-prem simulation** (`onprem-sim`) | `onprem-vpc`, BIND9 VM `onprem-dns`, HA VPN with BGP, lab-only proxy VM `hub-dns-proxy` |
| **AWS spoke** (`aws-spoke`) | VPC, public subnet, internet gateway (no NAT gateway), security group (DNS only from the hub, Cloud DNS's range and the VPC), t3.micro BIND9 server, virtual private gateway, customer gateway, Site-to-Site VPN with BGP, access by Session Manager with no SSH and no keys |
| **Azure spoke** (`azure-spoke`) | VNet with a DNS subnet and a GatewaySubnet, NSG, Ubuntu 24.04 BIND9 VM, zone-redundant VPN gateway (VpnGw1AZ), BGP, access by `az vm run-command`, no inbound from the internet |
| **Dashboard** (`dashboard`) | A small VM serving one page that asks the hub for four names |
| **CI/CD** | GitHub Actions with keyless OIDC for all three clouds |

### Where is "on-prem"?

There is no physical data center. The on-prem side is **simulated inside GCP**: a separate VPC (`onprem-vpc`, 10.40.1.0/24) with a BIND9 server, connected to the hub through a real HA VPN with BGP, exactly as a real data center would be. From the hub's point of view it is a remote site with its own DNS server.

One lab-only detail: Cloud DNS cannot forward over a VPN to a peer that sits in the same GCP project, because every VPC has a built-in return path for `35.199.192.0/19`. So the lab has a small proxy VM, `hub-dns-proxy` (10.10.0.60), and `fwd-onprem` targets the proxy. **A real data center, AWS and Azure do not need it.**

---

## ✅ The 4x4 Test Matrix

Every environment asked for names in all four namespaces, and every answer was correct.

| Asked from | `gcp.` | `aws.` | `azure.` | `onprem.` |
|---|:-:|:-:|:-:|:-:|
| **GCP hub and spokes** | ✅ | ✅ | ✅ | ✅ |
| **AWS** | ✅ | ✅ | ✅ | ✅ |
| **Azure** | ✅ | ✅ | ✅ | ✅ |
| **On-prem** | ✅ | ✅ | ✅ | ✅ |

From the AWS server, for example:

```text
app1.gcp.gcpcloudhub.in     10.10.0.50
db.onprem.gcpcloudhub.in    10.40.1.20
web.aws.gcpcloudhub.in      10.20.1.20
api.aws.gcpcloudhub.in      10.20.1.21
web.azure.gcpcloudhub.in    10.30.1.20     <- AWS to the hub to the Azure tunnel
api.azure.gcpcloudhub.in    10.30.1.21
```

Helper script for any VM: `scripts/test-dns.sh name [name...]` prints PASS or FAIL per name. GCP-side tests T1 to T6 with expected output are in [docs/gcp-test-runbook.md](docs/gcp-test-runbook.md).

---

## 💥 Failure Test: What Happens When a Cloud Goes Down

BGP to Azure was switched off on purpose to see what breaks, then switched back on.

| | BGP to Azure disabled | Restored |
|---|---|---|
| **Tunnel** | still ESTABLISHED | ESTABLISHED |
| **BGP** | Disabled | Established, 1 route learned |
| `app1.gcp`, `db.onprem`, `web.aws` | answered | answered |
| `web.azure` | **no answer** | 10.30.1.20 |
| A fresh Azure name | no answer | NXDOMAIN (Azure answered, which is correct for a name that does not exist) |

What it shows:
- **The failure stays inside one namespace.** Losing Azure takes down only `azure.` names. GCP, AWS and on-prem keep resolving.
- **The tunnel can look healthy while routing is broken.** Watch BGP, not only the tunnel state.
- **"No answer" and `NXDOMAIN` mean different things.** One is a broken path, the other is a working path to a server that says the name does not exist.

---

## 📺 One-URL Dashboard

A small page at `dashboard.gcp.gcpcloudhub.in` asks the hub for one name in each environment (`app.gcp.`, `app.aws.`, `app.azure.` and `app.onprem.`) and shows four cards. A "try a name" box lets you type any name and see who answered. Access is restricted to the author's IP. Details: [docs/dashboard-runbook.md](docs/dashboard-runbook.md).

![Dashboard, all four environments green](docs/snapshots/dashboard/01-dashboard-all-green.png)

The same page during the failure test: Azure goes red while the other three stay green, and it recovers when BGP comes back.

| Azure down | Azure restored |
|---|---|
| ![Azure down](docs/snapshots/dashboard/07-azure-down-dashboard.png) | ![Azure restored](docs/snapshots/dashboard/09-azure-restored-dashboard.png) |

---

## 🔁 CI/CD: Keyless on Three Clouds

GitHub Actions runs Terraform against GCP, AWS and Azure with **no stored keys, no passwords and no service account files.** Each cloud trusts a short-lived OIDC token that GitHub issues for this repository.

```mermaid
flowchart LR
    PR["Pull request or manual plan"] --> P["plan job<br/>read-only identities"]
    M["Manual apply or destroy<br/>on main"] --> P2["plan job"]
    P2 --> E["environment lab-apply"]
    E --> A["apply job<br/>write identities"]
    P --> T["GitHub OIDC token"]
    A --> T
    T --> G["GCP<br/>Workload Identity Federation"]
    T --> W["AWS<br/>IAM role via OIDC provider"]
    T --> Z["Azure<br/>managed identity<br/>federated credential"]
```

| Cloud | Mechanism | Read-only (plan) identity | Write (apply) identity |
|---|---|---|---|
| **GCP** | Workload Identity Federation | `tf-dns-lab-plan` (Viewer) | `tf-dns-lab` (trusts only the `lab-apply` environment) |
| **AWS** | IAM OIDC provider and roles | `tf-dns-lab-plan` (ReadOnlyAccess) | `tf-dns-lab-apply` (PowerUserAccess plus one narrow IAM policy) |
| **Azure** | Managed identity with federated credentials | `id-tf-dns-lab-plan` (Reader plus a role that reads VPN shared keys) | `id-tf-dns-lab-apply` (Contributor) |

How it is set up:
- **Two identities per cloud.** Pull requests and manual plans get read-only identities. Writes use a separate identity that trusts only the GitHub environment `lab-apply`.
- **State in a bucket.** Terraform state lives in a versioned Cloud Storage bucket, so a laptop and CI see the same lab.
- **Public repository, public logs.** The workflow prints only a short summary of resource actions, never raw plan output, and masks account IDs and IPs. Pull requests from forks get no token.
- **Approval gate.** The apply job runs in the `lab-apply` environment. This demo runs without required reviewers, and a reviewer rule can be switched on in the repository settings without changing any code.

A green run proves it: GCP, AWS and Azure log in, Terraform refreshes the real lab in all three clouds in about a minute, and the summary says **"No changes. The real lab matches the code."**

One-time setup (three scripts, then a few GitHub secrets) and the lessons from the first runs are in [docs/cicd-runbook.md](docs/cicd-runbook.md).

---

## 🧠 What I Found Along the Way

The useful part of a lab is what goes wrong. Each of these was hit for real.

| # | What happened | Cause | Fix |
|---|---|---|---|
| 1 | GCP to on-prem returned `SERVFAIL`, while on-prem to GCP worked | A packet capture showed queries reaching BIND and BIND answering, but replies never came back. The simulated on-prem is itself a VPC, and every VPC has a built-in path for `35.199.192.0/19`, so replies went to its own Cloud DNS | A small proxy VM (`hub-dns-proxy`) inside the hub. Real sites, AWS and Azure do not need it |
| 2 | AWS refused to create the VPN gateway | AWS's new account type blocks Site-to-Site VPN with a service control policy until you choose "Activate advanced features" | Activated it (irreversible, so a $20 budget alert was added first) |
| 3 | GCP allows only 2 HA VPN gateways per region | Both were already used | AWS shares the hub gateway on its second interface |
| 4 | Azure VPN gateway rejected the SKU | New gateways must be zone-redundant, and BGP needs VpnGw1 or higher | `VpnGw1AZ`. The gateway took about 26 minutes to build |
| 5 | Terraform tried to register about 50 Azure services and Cloud Shell dropped the connection | Default provider registration | Turned automatic registration off and registered only Network and Compute with `az` |
| 6 | Azure VM size had no capacity in Central India | `Standard_B1s` was unavailable | Picked the first free size (`Standard_B2s_v2`) and saved it in `terraform.tfvars` |
| 7 | Terraform wanted to destroy and rebuild the AWS server | Canonical published a newer Ubuntu image | Told Terraform to ignore image changes |
| 8 | Plain `dig` on a GCP VM did not test BIND | A GCP VM uses its own VPC's resolver, not BIND | Test BIND with `dig @127.0.0.1` |
| 9 | CI login to AWS failed with "Not authorized to perform sts:AssumeRoleWithWebIdentity" | GitHub now puts permanent numeric IDs in the token subject (`repo:owner@ID/repo@ID:...`). AWS and Azure match it exactly. GCP checks the repository attribute and was not affected | Trust both the plain and the numeric subject forms |
| 10 | Azure app registrations were blocked | A personal-account tenant with security defaults will not allow Entra apps | Switched to managed identities, which live in the Azure resource layer |
| 11 | CI plan failed with HTTP 500 on the Azure VPN connection | A read-only identity cannot read a VPN shared key, and Azure reports it as a 500 instead of "access denied" | A small custom role that reads only that key |

---

## 🔐 Security

- **No keys in the repository.** `terraform.tfvars`, `backend.tf`, state, plan files and credential files are git-ignored.
- **Keyless CI** for GCP, AWS and Azure, limited to this repository. Write identities trust one environment only.
- **No public IPs on the DNS and test VMs.** GCP VMs are reached through Identity-Aware Proxy, AWS through Session Manager, Azure through run-command.
- **DNS exposure is narrow.** Security groups and firewall rules allow port 53 only from the hub, Cloud DNS's forwarding range and the VPC itself.
- **Private zones at subdomain level**, so the public domain is never shadowed.
- **The dashboard is restricted to one IP**, never `0.0.0.0/0`.
- Delete any local cloud access keys when the lab ends.

---

## 💰 Cost

These resources bill by the hour **even when idle**: the Azure VPN gateway, the AWS and GCP VPN connections and tunnels, public IPs and the VMs.

| What | Rough cost |
|---|---|
| The whole lab while everything runs | about ₹35 to 40 per hour (about ₹850 to 950 per day) |
| Largest single item | the Azure VPN gateway |
| The GCP hub and spokes alone | about ₹125 per day |

These are estimates, and real bills arrive a day late. **Run teardown as soon as you are done.**

---

## 🚀 Reproduce It

**You need:** Terraform 1.6 or newer, the `gcloud` CLI, a GCP project with billing, an AWS account, an Azure subscription, and a domain you control.

The build goes in the same order as the story:

| Step | What | Guide |
|---|---|---|
| 1 | GCP hub and spokes, split-horizon, response policy | [docs/gcp-test-runbook.md](docs/gcp-test-runbook.md), [docs/public-zone-and-domain.md](docs/public-zone-and-domain.md) |
| 2 | On-prem simulation (BIND9 plus HA VPN with BGP) | [docs/onprem-runbook.md](docs/onprem-runbook.md) |
| 3 | AWS spoke | [docs/aws-runbook.md](docs/aws-runbook.md) |
| 4 | Azure spoke | [docs/azure-runbook.md](docs/azure-runbook.md) |
| 5 | The 4x4 matrix and the failure test | sections above |
| 6 | Dashboard | [docs/dashboard-runbook.md](docs/dashboard-runbook.md) |
| 7 | Keyless CI/CD | [docs/cicd-runbook.md](docs/cicd-runbook.md) |

Quick start for the GCP side:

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
cp backend.tf.example backend.tf              # edit the bucket name
cp terraform.tfvars.example terraform.tfvars  # edit project_id and the other values

# 4. Deploy
terraform init
terraform plan
terraform apply
```

Terraform contacts every provider on each run, so the AWS and Azure credentials must be present even for a GCP-only change. Sign-ins for AWS and Azure are covered in their runbooks.

---

## 🧹 Teardown

Destroy in this order, and confirm each step before the next:

1. **Public delegation first.** In `terraform/domain`, remove the `gcp` NS record so the public domain stays intact.
2. **The lab.** In `terraform/envs/lab`, run `terraform plan -destroy -out tfdestroy`, read it, then apply it. The Azure VPN gateway takes 10 to 20 minutes to delete.
3. **Check for leftovers:** `bash scripts/teardown-check.sh <PROJECT_ID>`, `az group list -o table`, and the AWS console for the region used.
4. **Remove the CI identities and keys:** the GCP service accounts and pool, the AWS roles and OIDC provider, the Azure managed-identity resource group and custom role, the GitHub secrets, and any local AWS access keys.

---

## 🚧 Known Limitations

- **On-prem is simulated.** It proves the DNS and VPN design, not a physical site. The proxy VM is a lab-only workaround.
- **One tunnel per cloud.** Production would use redundant tunnels on both gateway interfaces. AWS tunnel 2 is unused and shows Down, which is expected.
- **BIND9 servers are single VMs.** A real design would run at least two per environment.
- **No DNSSEC and no DNS-over-TLS.** Not covered by this lab.
- **Cost.** The hourly resources make this a lab to build, test and tear down, not to leave running.
- **The approval gate is off in the demo.** Turn on required reviewers on the `lab-apply` environment before using this pattern for anything real.

---

## 📖 Glossary

| Term | Meaning |
|---|---|
| **Hub and spoke** | One central VPC (`hub-vpc`) plus spoke VPCs, so DNS logic lives in one place |
| **Private zone** | DNS records visible only inside chosen VPCs |
| **DNS peering zone** | A spoke holds no records and hands the question to the hub |
| **Forwarding zone** | "For names under `aws.`, ask this server instead" |
| **Inbound server policy** | Gives the hub a resolver address (`10.10.0.3`) that other networks can ask |
| **Split-horizon DNS** | The same name returns different answers inside and outside |
| **Response policy** | DNS rules that override answers, a simple DNS firewall |
| **BIND9** | The classic open-source DNS server, the stand-in for a company's own DNS |
| **HA VPN** | An encrypted IPsec tunnel between GCP and the other side |
| **BGP and Cloud Router** | Routers that tell each other which networks they can reach, so nobody adds routes by hand. Each side has an ASN |
| **35.199.192.0/19** | The range Cloud DNS forwards queries from. The hub advertises it so replies can return through the tunnel |
| **OIDC / Workload Identity Federation** | A cloud trusts a short-lived token from GitHub instead of a stored key |
| **Managed identity (Azure)** | An identity that lives in the Azure resource layer, usable with federated credentials |

---

## 📸 Screenshots

Evidence for each environment: the console, the tunnels, the BGP sessions and the test output.

<!-- SNAPSHOTS:START -->
### aws

**vpn connection**

![vpn connection](docs/snapshots/aws/01-vpn-connection.png)

**aws dns instance**

![aws dns instance](docs/snapshots/aws/02-aws-dns-instance.png)

**aws test output**

![aws test output](docs/snapshots/aws/03-aws-test-output.png)

**gcp vpn tunnel**

![gcp vpn tunnel](docs/snapshots/aws/04-gcp-vpn-tunnel.png)

**gcp bgp**

![gcp bgp](docs/snapshots/aws/05-gcp-bgp.png)

**gcp fwd aws zone**

![gcp fwd aws zone](docs/snapshots/aws/06-gcp-fwd-aws-zone.png)

**all envs test**

![all envs test](docs/snapshots/aws/07-all-envs-test.png)

**aws matrix test**

![aws matrix test](docs/snapshots/aws/08-aws-matrix-test.png)

### azure

**azure vpn connection**

![azure vpn connection](docs/snapshots/azure/01-azure-vpn-connection.png)

**azure dns vm**

![azure dns vm](docs/snapshots/azure/02-azure-dns-vm.png)

**azure test output**

![azure test output](docs/snapshots/azure/03-azure-test-output.png)

**gcp vpn tunnels**

![gcp vpn tunnels](docs/snapshots/azure/04-gcp-vpn-tunnels.png)

**gcp routers bgp**

![gcp routers bgp](docs/snapshots/azure/05-gcp-routers-bgp.png)

**gcp dns zones**

![gcp dns zones](docs/snapshots/azure/06-gcp-dns-zones.png)

### dashboard

**dashboard all green**

![dashboard all green](docs/snapshots/dashboard/01-dashboard-all-green.png)

**try a name gcp**

![try a name gcp](docs/snapshots/dashboard/02-try-a-name-gcp.png)

**try a name aws**

![try a name aws](docs/snapshots/dashboard/03-try-a-name-aws.png)

**try a name azure**

![try a name azure](docs/snapshots/dashboard/04-try-a-name-azure.png)

**try a name onprem**

![try a name onprem](docs/snapshots/dashboard/05-try-a-name-onprem.png)

**azure down command**

![azure down command](docs/snapshots/dashboard/06-azure-down-command.png)

**azure down dashboard**

![azure down dashboard](docs/snapshots/dashboard/07-azure-down-dashboard.png)

**azure restore command**

![azure restore command](docs/snapshots/dashboard/08-azure-restore-command.png)

**azure restored dashboard**

![azure restored dashboard](docs/snapshots/dashboard/09-azure-restored-dashboard.png)

### failure-test

**bgp off azure names fail**

![bgp off azure names fail](docs/snapshots/failure-test/01-bgp-off-azure-names-fail.png)

**bgp on restored**

![bgp on restored](docs/snapshots/failure-test/02-bgp-on-restored.png)

### gcp

**dns zones**

![dns zones](docs/snapshots/gcp/03-dns-zones.png)

**vms**

![vms](docs/snapshots/gcp/05-vms.png)

**dns logs**

![dns logs](docs/snapshots/gcp/08-dns-logs.png)

**response policy**

![response policy](docs/snapshots/gcp/09-response-policy.png)

**public zone**

![public zone](docs/snapshots/gcp/10-public-zone.png)

### onprem

**vpn tunnels**

![vpn tunnels](docs/snapshots/onprem/01-vpn-tunnels.png)

**bgp session**

![bgp session](docs/snapshots/onprem/02-bgp-session.png)

**fwd onprem**

![fwd onprem](docs/snapshots/onprem/04-fwd-onprem.png)

**test output**

![test output](docs/snapshots/onprem/06-test-output.png)

<!-- SNAPSHOTS:END -->

---

## 📁 Repository Layout

```text
.
├── README.md
├── docs/
│   ├── images/                    # architecture diagram (PNG and SVG)
│   ├── snapshots/                 # screenshots per environment
│   ├── gcp-test-runbook.md        # tests T1 to T6 with expected output
│   ├── onprem-runbook.md
│   ├── aws-runbook.md
│   ├── azure-runbook.md
│   ├── dashboard-runbook.md
│   ├── cicd-runbook.md
│   ├── public-zone-and-domain.md
│   └── public-dns-migration.md
├── scripts/
│   ├── test-dns.sh                # resolve names and print PASS or FAIL
│   ├── teardown-check.sh          # list leftovers after destroy
│   ├── verify-domain-migration.sh
│   └── bootstrap-{gcp,aws,azure}-cicd.sh   # one-time keyless CI setup
├── .github/
│   ├── workflows/terraform.yml    # plan on PR, manual plan/apply/destroy on main
│   └── actions/lab-setup/         # shared login and init steps
└── terraform/
    ├── modules/
    │   ├── gcp-hub/               # VPC, private zone, inbound policy, forwarding zones, public records
    │   ├── gcp-spoke/             # spoke VPC, DNS peering, query logging, test VM
    │   ├── dns-response-policy/   # response policy and rules
    │   ├── onprem-sim/            # simulated data center: BIND9, HA VPN, BGP, proxy
    │   ├── aws-spoke/             # VPC, BIND9, Site-to-Site VPN with BGP
    │   ├── azure-spoke/           # VNet, BIND9, VPN gateway with BGP
    │   ├── dashboard/             # one-URL dashboard VM
    │   └── app-assets/            # shared page code for the app.* test pages
    └── envs/
        └── lab/                   # root module that wires everything together
```

---

<div align="center">

**Maintained by Bikram Singh** · GCP Infrastructure and DevOps Lead

*Google Cloud DNS · AWS · Azure · BIND9 · Terraform · HA VPN · BGP · GitHub Actions · OIDC*

</div>
