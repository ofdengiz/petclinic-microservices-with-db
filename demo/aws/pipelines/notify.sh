#!/bin/bash
# Sends "this pipeline failed" to everyone who subscribed to the SNS topic.
set -euo pipefail
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
aws sns publish --region "$AWS_REGION" \
    --topic-arn "arn:aws:sns:$AWS_REGION:$ACCOUNT:petclinic-demo-alerts" \
    --subject "FAILED: $JOB_NAME #$BUILD_NUMBER" \
    --message "$JOB_NAME #$BUILD_NUMBER failed. Log: ${BUILD_URL}console" \
    --query MessageId --output text
