#!/usr/bin/env bash
# One-time setup so GitHub Actions can run Terraform against your GCP project without any stored keys.
# Creates: state bucket, two Terraform service accounts (read-only "plan" and write "apply"), and a Workload
# Identity pool and provider locked to your repo. The write account can only be used from the GitHub
# environment "lab-apply", which needs a human approval.
# Safe to run again: it updates what exists.
# Run it in Cloud Shell (or Git Bash with gcloud installed) as a user who can manage IAM on the project.
#
# Usage: bash scripts/bootstrap-gcp-cicd.sh <project-id> [github-owner/repo] [region]

set -euo pipefail

PROJECT_ID="${1:?Usage: $0 <project-id> [github-owner/repo] [region]}"
GITHUB_REPO="${2:-bikram-singh/gcp-multicloud-dns-hub}"
REGION="${3:-asia-south1}"

SA_NAME="tf-dns-lab"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
PLAN_SA_NAME="tf-dns-lab-plan"
PLAN_SA_EMAIL="${PLAN_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
ENVIRONMENT="lab-apply"
POOL="github"
PROVIDER="github-oidc"
BUCKET="${PROJECT_ID}-tfstate"

echo ">> Project: ${PROJECT_ID}   Repo: ${GITHUB_REPO}   Region: ${REGION}"
gcloud config set project "${PROJECT_ID}" >/dev/null
PROJECT_NUMBER="$(gcloud projects describe "${PROJECT_ID}" --format='value(projectNumber)')"

echo ">> Enabling APIs"
gcloud services enable \
  serviceusage.googleapis.com \
  cloudresourcemanager.googleapis.com \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com \
  compute.googleapis.com \
  dns.googleapis.com \
  storage.googleapis.com \
  logging.googleapis.com \
  iap.googleapis.com

echo ">> State bucket gs://${BUCKET}"
if ! gcloud storage buckets describe "gs://${BUCKET}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${BUCKET}" --location="${REGION}" --uniform-bucket-level-access
fi
gcloud storage buckets update "gs://${BUCKET}" --versioning

echo ">> Write service account (apply) ${SA_EMAIL}"
if ! gcloud iam service-accounts describe "${SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${SA_NAME}" --display-name="Terraform DNS lab, apply (GitHub Actions)"
fi
for ROLE in roles/compute.admin roles/dns.admin roles/serviceusage.serviceUsageAdmin roles/iam.serviceAccountUser; do
  gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
    --member="serviceAccount:${SA_EMAIL}" --role="${ROLE}" --condition=None --quiet >/dev/null
done
gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" \
  --member="serviceAccount:${SA_EMAIL}" --role="roles/storage.objectAdmin" >/dev/null

echo ">> Read-only service account (plan) ${PLAN_SA_EMAIL}"
if ! gcloud iam service-accounts describe "${PLAN_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${PLAN_SA_NAME}" --display-name="Terraform DNS lab, plan only (GitHub Actions)"
fi
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${PLAN_SA_EMAIL}" --role="roles/viewer" --condition=None --quiet >/dev/null
gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" \
  --member="serviceAccount:${PLAN_SA_EMAIL}" --role="roles/storage.objectViewer" >/dev/null

echo ">> Workload Identity pool and provider (only ${GITHUB_REPO} can use it)"
if ! gcloud iam workload-identity-pools describe "${POOL}" --location=global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "${POOL}" --location=global --display-name="GitHub Actions"
fi
MAPPING="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref,attribute.environment=assertion.environment"
if ! gcloud iam workload-identity-pools providers describe "${PROVIDER}" --location=global --workload-identity-pool="${POOL}" >/dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "${PROVIDER}" \
    --location=global \
    --workload-identity-pool="${POOL}" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="${MAPPING}" \
    --attribute-condition="assertion.repository=='${GITHUB_REPO}'"
else
  gcloud iam workload-identity-pools providers update-oidc "${PROVIDER}" \
    --location=global \
    --workload-identity-pool="${POOL}" \
    --attribute-mapping="${MAPPING}" \
    --attribute-condition="assertion.repository=='${GITHUB_REPO}'"
fi

POOL_PATH="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL}"

# Plan account: any workflow run from this repository (it is read-only, so that is safe).
gcloud iam service-accounts add-iam-policy-binding "${PLAN_SA_EMAIL}" \
  --role="roles/iam.workloadIdentityUser" \
  --member="${POOL_PATH}/attribute.repository/${GITHUB_REPO}" >/dev/null

# Apply account: only jobs that run in the "${ENVIRONMENT}" environment. Remove the older repository-wide binding.
gcloud iam service-accounts remove-iam-policy-binding "${SA_EMAIL}" \
  --role="roles/iam.workloadIdentityUser" \
  --member="${POOL_PATH}/attribute.repository/${GITHUB_REPO}" >/dev/null 2>&1 || true
gcloud iam service-accounts add-iam-policy-binding "${SA_EMAIL}" \
  --role="roles/iam.workloadIdentityUser" \
  --member="${POOL_PATH}/attribute.environment/${ENVIRONMENT}" >/dev/null

cat <<EOF

Done with GCP. In GitHub open:
  ${GITHUB_REPO} -> Settings -> Secrets and variables -> Actions -> Secrets tab -> New repository secret
(secrets, not variables: this repository is public and secrets are masked in logs)

  GCP_WIF_PROVIDER = projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL}/providers/${PROVIDER}
  GCP_TF_SA        = ${SA_EMAIL}
  GCP_TF_PLAN_SA   = ${PLAN_SA_EMAIL}
  TF_STATE_BUCKET  = ${BUCKET}
  TFVARS_LAB       = (paste the full contents of your terraform/envs/lab/terraform.tfvars)

Also create a GitHub environment named ${ENVIRONMENT} (Settings -> Environments) and add yourself as a required reviewer.
Use the same bucket in your local backend.tf so local runs and CI share one state.
EOF
