#!/bin/bash
# Usage: smoke-test.sh <namespace>
# Opens the main pages through the gateway, from inside the cluster.
set -euo pipefail
export PATH=$PATH:/usr/local/bin
for page in customer/owners vet/vets visit/owners/6/pets/7/visits; do
    kubectl exec -n "$1" deploy/api-gateway -c api-gateway -- \
        curl -fsS -m 10 -o /dev/null -w "$page %{http_code}\n" "http://localhost:8080/api/$page"
done
