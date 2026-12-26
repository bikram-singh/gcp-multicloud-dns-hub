#!/usr/bin/env bash
# One-time setup so GitHub Actions can use your AWS account without access keys.
# Creates the GitHub OIDC identity provider and two IAM roles:
#   tf-dns-lab-plan   read-only, for pull requests and manual plans
#   tf-dns-lab-apply  can build the lab, and only trusts jobs in the GitHub environment "lab-apply"
# Safe to run again.
# Run it in AWS CloudShell (the >_ icon in the AWS console top bar). No keys needed there.
#
# GitHub now puts permanent numeric IDs into the token subject (repo:owner@OWNER_ID/repo@REPO_ID:...).
# The trust rules below accept both that form and the older plain form.
#
# Usage: bash scripts/bootstrap-aws-cicd.sh [github-owner/repo] [owner@OWNER_ID/repo@REPO_ID]

set -euo pipefail

GITHUB_REPO="${1:-bikram-singh/gcp-multicloud-dns-hub}"
SUBJECT_ID="${2:-bikram-singh@144786290/gcp-multicloud-dns-hub@1415888852}"
ENVIRONMENT="lab-apply"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

echo ">> OIDC identity provider for GitHub"
if ! aws iam get-open-id-connect-provider --open-id-connect-provider-arn "${OIDC_ARN}" >/dev/null 2>&1; then
  aws iam create-open-id-connect-provider \
    --url https://token.actions.githubusercontent.com \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 1c58a3a8518e8759bf075b76b750d4f2df264fcd >/dev/null
fi

make_role() {
  local name="$1" trust="$2"
  if aws iam get-role --role-name "${name}" >/dev/null 2>&1; then
    aws iam update-assume-role-policy --role-name "${name}" --policy-document "${trust}"
  else
    aws iam create-role --role-name "${name}" --assume-role-policy-document "${trust}" \
      --description "GitHub Actions (${GITHUB_REPO}) for the multicloud DNS lab" >/dev/null
  fi
}

PLAN_TRUST="$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Federated": "${OIDC_ARN}"},
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {"token.actions.githubusercontent.com:aud": "sts.amazonaws.com"},
      "StringLike": {"token.actions.githubusercontent.com:sub": [
        "repo:${GITHUB_REPO}:pull_request",
        "repo:${GITHUB_REPO}:ref:refs/heads/main",
        "repo:${SUBJECT_ID}:pull_request",
        "repo:${SUBJECT_ID}:ref:refs/heads/main"
      ]}
    }
  }]
}
JSON
)"

APPLY_TRUST="$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Federated": "${OIDC_ARN}"},
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
        "token.actions.githubusercontent.com:sub": [
          "repo:${GITHUB_REPO}:environment:${ENVIRONMENT}",
          "repo:${SUBJECT_ID}:environment:${ENVIRONMENT}"
        ]
      }
    }
  }]
}
JSON
)"

echo ">> Role tf-dns-lab-plan (read-only)"
make_role tf-dns-lab-plan "${PLAN_TRUST}"
aws iam attach-role-policy --role-name tf-dns-lab-plan --policy-arn arn:aws:iam::aws:policy/ReadOnlyAccess

echo ">> Role tf-dns-lab-apply (build the lab)"
make_role tf-dns-lab-apply "${APPLY_TRUST}"
aws iam attach-role-policy --role-name tf-dns-lab-apply --policy-arn arn:aws:iam::aws:policy/PowerUserAccess
# PowerUserAccess has no IAM. The lab creates exactly one role and instance profile (for Session Manager), so allow only those.
aws iam put-role-policy --role-name tf-dns-lab-apply --policy-name lab-ssm-role-only --policy-document "$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "iam:*",
    "Resource": [
      "arn:aws:iam::${ACCOUNT_ID}:role/aws-spoke-dns-ssm",
      "arn:aws:iam::${ACCOUNT_ID}:instance-profile/aws-spoke-dns-ssm"
    ]
  }]
}
JSON
)"

cat <<EOF

Done with AWS. Add these two GitHub repository secrets
(Settings -> Secrets and variables -> Actions -> Secrets):

  AWS_ROLE_PLAN  = arn:aws:iam::${ACCOUNT_ID}:role/tf-dns-lab-plan
  AWS_ROLE_APPLY = arn:aws:iam::${ACCOUNT_ID}:role/tf-dns-lab-apply

The account number is part of those values. Do not post them or screenshot this output.
EOF
