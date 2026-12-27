#!/bin/bash
# Usage: regression-test.sh <namespace>
# Saves a visit and reads it back: gateway, visits-service and database together.
set -euo pipefail
export PATH=$PATH:/usr/local/bin
NOTE="regression test $(date -u +%FT%TZ)"
URL=http://localhost:8080/api/visit/owners/6/pets/7/visits
in_gateway() { kubectl exec -n "$1" deploy/api-gateway -c api-gateway -- "${@:2}"; }

in_gateway "$1" curl -fsS -m 10 -o /dev/null -w "save visit %{http_code}\n" \
    -H "Content-Type: application/json" -d "{\"date\":\"$(date -u +%F)\",\"description\":\"$NOTE\"}" "$URL"
in_gateway "$1" curl -fsS -m 10 "$URL" | grep -qF "$NOTE"
echo "read visit back OK"
