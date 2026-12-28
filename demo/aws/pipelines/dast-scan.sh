#!/bin/bash
# Usage: dast-scan.sh <namespace>
# Visits the running site like a browser and checks its answers (DAST, OWASP ZAP).
# It only looks, it does not attack. A new high-risk problem stops the pipeline.
set -euo pipefail
export PATH=$PATH:/usr/local/bin
ZAP=ghcr.io/zaproxy/zaproxy@sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c
ACCEPTED=demo/aws/pipelines/accepted-dast.txt

kubectl port-forward -n "$1" deploy/api-gateway 18080:8080 > /dev/null 2>&1 &
trap 'kill %1' EXIT
curl -fs --retry 10 --retry-delay 2 --retry-connrefused -o /dev/null http://localhost:18080/

rm -rf zap-report && mkdir -m 777 zap-report
docker run --rm --network host -v "$PWD/zap-report:/zap/wrk" $ZAP \
    zap-baseline.py -t http://localhost:18080 -m 1 -I -J report.json | grep -E "^(WARN|FAIL)-NEW" || true

jq -r '[.site[].alerts[]] | "High: \(map(select(.riskcode == "3")) | length), Medium: \(map(select(.riskcode == "2")) | length), Low: \(map(select(.riskcode == "1")) | length)"' zap-report/report.json
jq -r '.site[].alerts[] | select(.riskcode == "3") | .name as $name | .instances[].evidence
    | "\($name): \(gsub("[^A-Za-z0-9.]+"; " ") | ltrimstr(" ") | rtrimstr(" "))"' zap-report/report.json | sort -u > zap-report/high.txt

NEW=$(grep -vxFf <(grep -v '^#' "$ACCEPTED" | tr -d '\r') zap-report/high.txt || true)
if [ -n "$NEW" ]; then
    echo "STOP: new high-risk problems:"
    echo "$NEW"
    exit 1
fi
echo "OK, no new high-risk problem"
