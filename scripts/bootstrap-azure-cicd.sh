#!/usr/bin/env bash
# One-time setup so GitHub Actions can use your Azure subscription without passwords or secrets.
# Creates two Entra app registrations with federated credentials (trust in GitHub tokens):
#   tf-dns-lab-plan   Reader, for pull requests and manual plans
#   tf-dns-lab-apply  Contributor, and only trusts jobs in the GitHub environment "lab-apply"
# Safe to run again.
# Run it where you are signed in with "az login" (your Cloud Shell), on the subscription the lab uses.
#
# GitHub now puts permanent numeric IDs into the token subject (repo:owner@OWNER_ID/repo@REPO_ID:...),
# and Azure needs an exact match, so credentials are created for that form (the older form is kept too).
#
# Usage: bash scripts/bootstrap-azure-cicd.sh [github-owner/repo] [owner@OWNER_ID/repo@REPO_ID]

set -euo pipefail

GITHUB_REPO="${1:-bikram-singh/gcp-multicloud-dns-hub}"
SUBJECT_ID="${2:-bikram-singh@144786290/gcp-multicloud-dns-hub@1415888852}"
ENVIRONMENT="lab-apply"
SUB_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"

ensure_app() {
  local name="$1" role="$2" app_id sp_id
  app_id="$(az ad app list --display-name "${name}" --query "[0].appId" -o tsv)"
  if [ -z "${app_id}" ]; then
    app_id="$(az ad app create --display-name "${name}" --query appId -o tsv)"
  fi
  sp_id="$(az ad sp show --id "${app_id}" --query id -o tsv 2>/dev/null || true)"
  if [ -z "${sp_id}" ]; then
    sp_id="$(az ad sp create --id "${app_id}" --query id -o tsv)"
  fi
  if [ -z "$(az role assignment list --assignee "${sp_id}" --role "${role}" --scope "/subscriptions/${SUB_ID}" --query "[0].id" -o tsv)" ]; then
    az role assignment create --assignee-object-id "${sp_id}" --assignee-principal-type ServicePrincipal \
      --role "${role}" --scope "/subscriptions/${SUB_ID}" >/dev/null
  fi
  echo "${app_id}"
}

ensure_federated() {
  local app_id="$1" cred_name="$2" subject="$3"
  if [ -z "$(az ad app federated-credential list --id "${app_id}" --query "[?name=='${cred_name}'].name | [0]" -o tsv)" ]; then
    az ad app federated-credential create --id "${app_id}" --parameters "{
      \"name\": \"${cred_name}\",
      \"issuer\": \"https://token.actions.githubusercontent.com\",
      \"subject\": \"${subject}\",
      \"audiences\": [\"api://AzureADTokenExchange\"]
    }" >/dev/null
  fi
}

echo ">> App tf-dns-lab-plan (Reader)"
PLAN_APP="$(ensure_app tf-dns-lab-plan Reader)"
ensure_federated "${PLAN_APP}" github-pull-request "repo:${GITHUB_REPO}:pull_request"
ensure_federated "${PLAN_APP}" github-main "repo:${GITHUB_REPO}:ref:refs/heads/main"
ensure_federated "${PLAN_APP}" github-pull-request-id "repo:${SUBJECT_ID}:pull_request"
ensure_federated "${PLAN_APP}" github-main-id "repo:${SUBJECT_ID}:ref:refs/heads/main"

echo ">> App tf-dns-lab-apply (Contributor)"
APPLY_APP="$(ensure_app tf-dns-lab-apply Contributor)"
ensure_federated "${APPLY_APP}" github-environment "repo:${GITHUB_REPO}:environment:${ENVIRONMENT}"
ensure_federated "${APPLY_APP}" github-environment-id "repo:${SUBJECT_ID}:environment:${ENVIRONMENT}"

cat <<EOF

Done with Azure. Add these four GitHub repository secrets
(Settings -> Secrets and variables -> Actions -> Secrets):

  AZURE_TENANT_ID        = ${TENANT_ID}
  AZURE_SUBSCRIPTION_ID  = ${SUB_ID}
  AZURE_CLIENT_ID_PLAN   = ${PLAN_APP}
  AZURE_CLIENT_ID_APPLY  = ${APPLY_APP}

Do not post these values or screenshot this output.
EOF
