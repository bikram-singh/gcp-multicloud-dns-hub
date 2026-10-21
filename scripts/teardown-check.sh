#!/usr/bin/env bash
# After terraform destroy, list anything in the project that can still cost money or hold DNS config.
# Usage: bash scripts/teardown-check.sh <project-id>

set -u

PROJECT_ID="${1:?Usage: $0 <project-id>}"

run() {
  echo
  echo "== $1 =="
  shift
  "$@" 2>&1 || true
}

run "VM instances" gcloud compute instances list --project "${PROJECT_ID}"
run "Cloud Routers (NAT lives here)" gcloud compute routers list --project "${PROJECT_ID}"
run "HA VPN gateways" gcloud compute vpn-gateways list --project "${PROJECT_ID}"
run "VPN tunnels" gcloud compute vpn-tunnels list --project "${PROJECT_ID}"
run "Reserved addresses (includes DNS inbound forwarders)" gcloud compute addresses list --project "${PROJECT_ID}"
run "VPC networks" gcloud compute networks list --project "${PROJECT_ID}"
run "DNS managed zones" gcloud dns managed-zones list --project "${PROJECT_ID}"
run "DNS server policies" gcloud dns policies list --project "${PROJECT_ID}"
run "DNS response policies" gcloud dns response-policies list --project "${PROJECT_ID}"

echo
echo "Anything listed above that belongs to this lab should be removed. The public zone and the state bucket can stay (they cost very little)."
