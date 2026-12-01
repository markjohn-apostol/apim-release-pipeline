#!/usr/bin/env bash
# Management-plane smoke tests (plan section 4.3). Runs from a GitHub-hosted runner: ARM only, never the gateway.
# Usage (from an env directory after apply, with az logged in): ../../scripts/smoke-test.sh
set -euo pipefail

rg="$(terraform output -raw resource_group_name)"
apim="$(terraform output -raw apim_name)"
apim_id="$(terraform output -raw apim_id)"
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1: $2"; else echo "FAIL $1: expected '$3' got '$2'"; fail=1; fi; }

info="$(az apim show -g "$rg" -n "$apim" -o json)"
state="$(jq -r '.provisioningState' <<<"$info")"
vnet="$(jq -r '.virtualNetworkType' <<<"$info")"
ip="$(jq -r '(.privateIpAddresses // .privateIPAddresses // [])[0] // ""' <<<"$info")"
check "provisioningState" "$state" "Succeeded"
check "virtualNetworkType" "$vnet" "Internal"
if [ -n "$ip" ]; then echo "PASS private IP assigned"; else echo "FAIL no private IP"; fail=1; fi

for prefix in "" portal. developer. management. scm.; do
  zone="${apim}.${prefix}azure-api.net"
  rec="$(az network private-dns record-set a show -g "$rg" -z "$zone" -n @ --query 'aRecords[0].ipv4Address' -o tsv 2>/dev/null || true)"
  check "DNS A record $zone" "$rec" "$ip"
done

diag="$(az monitor diagnostic-settings list --resource "$apim_id" -o json | jq -r '(.value // .) | length')"
if [ "$diag" -ge 1 ]; then echo "PASS diagnostic setting present"; else echo "FAIL no diagnostic setting"; fail=1; fi

exit "$fail"
