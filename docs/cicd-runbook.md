# CI/CD with keyless OIDC (GCP, AWS and Azure)

GitHub Actions runs Terraform against all three clouds without any stored password or key. For each run, GitHub issues a short-lived signed token that says which repository and environment the job belongs to. Each cloud checks the token against a trust rule you set once, then hands back temporary credentials.

## How it works

| Cloud | Trust object | Plan identity (read-only) | Apply identity (can change things) |
|---|---|---|---|
| GCP | Workload Identity pool `github`, provider `github-oidc` | service account `tf-dns-lab-plan` (Viewer) | service account `tf-dns-lab` |
| AWS | IAM OIDC provider for `token.actions.githubusercontent.com` | role `tf-dns-lab-plan` (ReadOnlyAccess) | role `tf-dns-lab-apply` (PowerUser, plus IAM for one named role) |
| Azure | Managed identity with federated credentials | `id-tf-dns-lab-plan` (Reader + a small role that reads VPN shared keys) | `id-tf-dns-lab-apply` (Contributor) |

- **Pull request:** the `plan` job runs with the read-only identities and prints a summary of what would change. It cannot change anything.
- **Manual run, action `plan`:** same as above, on demand.
- **Manual run, action `apply` or `destroy`:** the `plan` job runs first, then the `apply` job waits for your approval in the `lab-apply` environment. Only tokens from that environment are trusted by the write identities, so a pull request can never reach them. A destroy also needs the word `destroy-lab` typed in the confirm box.
- **Public repository, public logs:** the workflow prints a short summary, never the raw plan, and masks the subscription ID, tenant ID and any IP address found in your tfvars.

## One-time setup

**0. Check where your state lives.** CI and your laptop must share one state, or CI will think nothing exists. In Cloud Shell, `cat ~/gcp-multicloud-dns-hub/terraform/envs/lab/backend.tf` must show a `gcs` backend with bucket `<project>-tfstate`. If it does not exist, migrate first: copy `backend.tf.example` to `backend.tf`, then `terraform init -migrate-state`.

**1. GCP** (Cloud Shell): `bash scripts/bootstrap-gcp-cicd.sh <PROJECT_ID>`. It prints the GCP secrets.

**2. AWS** (AWS CloudShell, no keys needed): clone the repo and run `bash scripts/bootstrap-aws-cicd.sh`. It prints two role ARNs.

**3. Azure** (Cloud Shell with `az login`): `bash scripts/bootstrap-azure-cicd.sh`. It prints four IDs.

**4. GitHub secrets.** Create every printed value under Settings, Secrets and variables, Actions, Secrets. Add `TFVARS_LAB` with the full contents of `terraform/envs/lab/terraform.tfvars`. Use secrets, not variables, so values are masked in logs.

**5. GitHub environment.** Settings, Environments, New environment `lab-apply`, then add yourself under Required reviewers.

## Prove it works

1. **Keyless login on all three clouds:** Actions, terraform, Run workflow, action `plan`. A healthy lab shows "No changes. The real lab matches the code." That single result proves GCP, AWS and Azure logins, and the shared state.
2. **Approval gate:** run again with action `apply`. The `apply` job stops at "Waiting for review". Click Reject. Nothing was changed, and the gate is proven.
3. **Isolation:** a pull request cannot assume the write identities, because their trust rule names only the `lab-apply` environment.

## Cleanup when the lab ends

Delete the three bootstrap identities: the GCP service accounts and pool, the AWS roles and OIDC provider, and the resource group `rg-cicd-identities` (holds the two Azure managed identities; also delete the custom role `dns-lab-vpn-key-reader`). Remove the GitHub secrets.

## Lessons from the first runs

- GitHub now puts permanent numeric IDs in the token subject, for example `repo:OWNER@OWNERID/REPO@REPOID:ref:refs/heads/main`. AWS and Azure match the subject exactly, so the bootstrap scripts trust both the plain and the numeric form. GCP checks the repository attribute and is not affected.
- Azure uses managed identities, not Entra app registrations. They live in the Azure resource layer, so they work even where the directory blocks app creation (personal accounts, security defaults).
- The read-only Azure identity needs one extra role to read a VPN connection's shared key. Without it the plan fails with a misleading HTTP 500.
- A plan run takes about a minute. It prints only a summary of resource actions, never raw output, because the repository is public.

