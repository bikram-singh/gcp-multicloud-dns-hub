#!/usr/bin/env bash
# Compares answers from the old (Hostinger) and new (Cloud DNS) name servers, record by record.
# Run it BEFORE changing the nameservers. Every line must say PASS.
#
# Usage: bash scripts/verify-domain-migration.sh <one-cloud-dns-nameserver> [hostinger-ns] [domain]
#   e.g. bash scripts/verify-domain-migration.sh ns-cloud-a1.googledomains.com
set -u

NEW_NS="${1:?Usage: $0 <one-cloud-dns-nameserver> [hostinger-ns] [domain]}"
OLD_NS="${2:-artemis.dns-parking.com}"
DOMAIN="${3:-gcpcloudhub.in}"

# "<name> <type>"; @ is the apex. www and the apex A are included to catch hidden parking records.
CHECKS=(
  "@ MX"
  "@ TXT"
  "@ A"
  "www A"
  "www CNAME"
  "agentops A"
  "admin.agentops A"
  "autodiscover CNAME"
  "autoconfig CNAME"
  "hostingermail-a._domainkey CNAME"
  "hostingermail-b._domainkey CNAME"
  "hostingermail-c._domainkey CNAME"
  "_dmarc TXT"
  "78900553 CNAME"
  "78899980 CNAME"
  "szombdvrwm32 CNAME"
)

ask() { # <server> <type> <fqdn>
  dig +short +time=3 +tries=2 "$2" "$3" "@$1" | tr 'A-Z' 'a-z' | sort
}

fail=0
for c in "${CHECKS[@]}"; do
  name="${c% *}"
  type="${c#* }"
  if [ "$name" = "@" ]; then fqdn="$DOMAIN"; else fqdn="$name.$DOMAIN"; fi
  old="$(ask "$OLD_NS" "$type" "$fqdn")"
  new="$(ask "$NEW_NS" "$type" "$fqdn")"
  if [ "$old" = "$new" ]; then
    printf 'PASS  %-6s %s\n' "$type" "$fqdn"
  else
    fail=1
    printf 'DIFF  %-6s %s\n' "$type" "$fqdn"
    printf '      hostinger: %s\n' "$(echo "$old" | tr '\n' ' ')"
    printf '      cloud dns: %s\n' "$(echo "$new" | tr '\n' ' ')"
  fi
done

echo
if [ "$fail" -eq 0 ]; then
  echo "All records match. It is safe to switch the nameservers."
else
  echo "Differences found. Do NOT switch the nameservers yet."
fi
exit "$fail"
