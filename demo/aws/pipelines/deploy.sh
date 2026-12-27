#!/bin/bash
# Usage: deploy.sh <namespace> <image tag>
# Installs an image that already exists in ECR. Nothing is built here.
set -euo pipefail
NS=$1 TAG=$2
export PATH=$PATH:/usr/local/bin
aws eks update-kubeconfig --region "$AWS_REGION" --name petclinic-demo > /dev/null

OPTIONS=()
if [ "$NS" != petclinic ]; then
    # Only QA has monitoring and a public address.
    OPTIONS=(--set monitoring=false,cpuRequest=50m,services.api-gateway.nodePort=null)
fi
# --atomic goes back to the previous release if a pod never becomes ready.
helm upgrade --install petclinic demo/chart -n "$NS" \
    --set imageRepo="$ECR_REPO",imageTag="$TAG" "${OPTIONS[@]}" --atomic --timeout 10m > /dev/null
helm history petclinic -n "$NS" --max 3
