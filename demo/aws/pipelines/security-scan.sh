#!/bin/bash
# Checks the code (SAST) and the libraries (SCA) before any image is built.
set -euo pipefail
SEMGREP=semgrep/semgrep@sha256:0c8dfa7aa1ca8c50233ec9110e8cd88d139dedd603d56507493f74c6f4b3e062   # 1.187.0
GRYPE=anchore/grype@sha256:661583704a253c0448ed63998b5ea2cd9d5a76ee71eedc4aed439b8ce3e93a1c       # 0.122.1
ACCEPTED=demo/aws/pipelines/accepted-libraries.txt

echo "== SAST: serious problems in our own code"
docker run --rm -v "$PWD:/src:ro" -w /src $SEMGREP \
    semgrep scan --config p/java --config p/secrets --metrics=off --severity ERROR --error --quiet .
echo "OK, none found"

echo "== SCA: libraries with critical vulnerabilities"
for s in $SERVICES; do
    docker run --rm -v "$PWD/spring-petclinic-$s/target:/app:ro" -v grype-db:/db -e GRYPE_DB_CACHE_DIR=/db \
        $GRYPE dir:/app -q -o json |
        jq -r '.matches[] | select(.vulnerability.severity == "Critical") | "\(.artifact.name) \(.artifact.version)"'
done | tr -d '\r' | sort -u > critical-libraries.txt
echo "$(wc -l < critical-libraries.txt) libraries have critical vulnerabilities"

NEW=$(grep -vxFf <(grep -v '^#' "$ACCEPTED" | tr -d '\r') critical-libraries.txt || true)
if [ -n "$NEW" ]; then
    echo "STOP: these are not on the accepted list:"
    echo "$NEW"
    exit 1
fi
echo "OK, all of them are known and on the accepted list"
