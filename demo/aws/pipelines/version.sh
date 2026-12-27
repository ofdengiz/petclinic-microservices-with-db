#!/bin/bash
# Usage: version.sh <namespace>
# Prints the image tag that runs in an environment.
set -euo pipefail
export PATH=$PATH:/usr/local/bin
aws eks update-kubeconfig --region "$AWS_REGION" --name petclinic-demo > /dev/null
helm get values petclinic -n "$1" -o json | jq -er .imageTag
