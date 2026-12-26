#!/usr/bin/env bash
# One-time setup so GitHub Actions can use your Azure subscription without passwords or secrets.
# Creates two user-assigned managed identities with federated credentials (trust in GitHub tokens):
#   id-tf-dns-lab-plan   Reader, for pull requests and manual plans
#   id-tf-dns-lab-apply  Contributor, and only trusts jobs in the GitHub environment "lab-apply"
# Managed identities live in the Azure resource layer, so this needs no Microsoft Entra (directory) permissions,
# which personal-account tenants often block.
# They sit in their own resource group, so destroying the lab does not remove them.
# GitHub now puts permanent numeric IDs into the token subject (repo:owner@OWNER_ID/repo@REPO_ID:...).
# Azure needs an exact match, so credentials are created for both that form and the older plain form.
# Safe to run again.
# Run it where you are signed in with "az login" (your Cloud Shell), on the subscription the lab uses.
#
# Usage: bash scripts/bootstrap-azure-cicd.sh [github-owner/repo] [owner@OWNER_ID/repo@REPO_ID]

set -euo pipefail

GITHUB_REPO="${1:-bikram-singh/gcp-multicloud-dns-hub}"
SUBJECT_ID="${2:-bikram-singh@144786290/gcp-multicloud-dns-hub@1415888852}"
ENVIRONMENT="lab-apply"
LOCATION="${LOCATION:-centralindia}"
RG="rg-cicd-identities"
SUB_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"

echo ">> Resource group ${RG} and provider registration"
az provider register --namespace Microsoft.ManagedIdentity --wait
az group create --name "${RG}" --location "${LOCATION}" --output none

ensure_identity() {
  local name="$1" role="$2" principal_id
  az identity create --resource-group "${RG}" --name "${name}" --location "${LOCATION}" --output none
  principal_id="$(az identity show --resource-group "${RG}" --name "${name}" --query principalId -o tsv)"
  if [ -z "$(az role assignment list --assignee "${principal_id}" --role "${role}" --scope "/subscriptions/${SUB_ID}" --query "[0].id" -o tsv)" ]; then
    # A brand-new identity can take a few seconds to be visible, so retry.
    for _ in 1 2 3 4 5 6; do
      if az role assignment create --assignee-object-id "${principal_id}" --assignee-principal-type ServicePrincipal \
        --role "${role}" --scope "/subscriptions/${SUB_ID}" --output none 2>/dev/null; then
        break
      fi
      sleep 10
    done
  fi
}

ensure_federated() {
  local identity="$1" cred_name="$2" subject="$3"
  if [ -z "$(az identity federated-credential list --resource-group "${RG}" --identity-name "${identity}" --query "[?name=='${cred_name}'].name | [0]" -o tsv)" ]; then
    az identity federated-credential create --resource-group "${RG}" --identity-name "${identity}" --name "${cred_name}" \
      --issuer "https://token.actions.githubusercontent.com" --subject "${subject}" \
      --audiences "api://AzureADTokenExchange" --output none
  fi
}

echo ">> Identity id-tf-dns-lab-plan (Reader)"
ensure_identity id-tf-dns-lab-plan Reader
ensure_federated id-tf-dns-lab-plan github-pull-request "repo:${GITHUB_REPO}:pull_request"
ensure_federated id-tf-dns-lab-plan github-main "repo:${GITHUB_REPO}:ref:refs/heads/main"
ensure_federated id-tf-dns-lab-plan github-pull-request-id "repo:${SUBJECT_ID}:pull_request"
ensure_federated id-tf-dns-lab-plan github-main-id "repo:${SUBJECT_ID}:ref:refs/heads/main"

echo ">> Identity id-tf-dns-lab-apply (Contributor)"
ensure_identity id-tf-dns-lab-apply Contributor
ensure_federated id-tf-dns-lab-apply github-environment "repo:${GITHUB_REPO}:environment:${ENVIRONMENT}"
ensure_federated id-tf-dns-lab-apply github-environment-id "repo:${SUBJECT_ID}:environment:${ENVIRONMENT}"

echo ">> Custom role dns-lab-vpn-key-reader (lets the plan identity read VPN shared keys, nothing else)"
if [ -z "$(az role definition list --name dns-lab-vpn-key-reader --query "[0].name" -o tsv)" ]; then
  az role definition create --output none --role-definition "{\"Name\":\"dns-lab-vpn-key-reader\",\"Description\":\"Read VPN connection shared keys (lab CI plan)\",\"Actions\":[\"Microsoft.Network/connections/sharedKey/*\"],\"AssignableScopes\":[\"/subscriptions/${SUB_ID}\"]}"
  sleep 20
fi
PLAN_PRINCIPAL="$(az identity show --resource-group "${RG}" --name id-tf-dns-lab-plan --query principalId -o tsv)"
if [ -z "$(az role assignment list --assignee "${PLAN_PRINCIPAL}" --role dns-lab-vpn-key-reader --scope "/subscriptions/${SUB_ID}" --query "[0].id" -o tsv)" ]; then
  az role assignment create --assignee-object-id "${PLAN_PRINCIPAL}" --assignee-principal-type ServicePrincipal \
    --role dns-lab-vpn-key-reader --scope "/subscriptions/${SUB_ID}" --output none
fi

PLAN_CLIENT="$(az identity show --resource-group "${RG}" --name id-tf-dns-lab-plan --query clientId -o tsv)"
APPLY_CLIENT="$(az identity show --resource-group "${RG}" --name id-tf-dns-lab-apply --query clientId -o tsv)"

cat <<EOF

Done with Azure. Set these four GitHub repository secrets
(Settings -> Secrets and variables -> Actions -> Secrets). The two client IDs are NEW, so edit the old secrets:

  AZURE_TENANT_ID        = ${TENANT_ID}
  AZURE_SUBSCRIPTION_ID  = ${SUB_ID}
  AZURE_CLIENT_ID_PLAN   = ${PLAN_CLIENT}
  AZURE_CLIENT_ID_APPLY  = ${APPLY_CLIENT}

Do not post these values or screenshot this output.
EOF
