#!/bin/bash

set -euo pipefail

NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"
INGRESS_NAME="${INGRESS_NAME:-devops-java-app-ingress}"
EXPECTED_VERSION="${1:-}"

ALB_HOST=""

echo "===== Waiting for ALB DNS Name ====="

for attempt in $(seq 1 120); do

    ALB_HOST=$(kubectl get ingress "$INGRESS_NAME" \
        -n "$NAMESPACE" \
        -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

    if [ -n "$ALB_HOST" ]; then
        break
    fi

    sleep 5
done

if [ -z "$ALB_HOST" ]; then
    echo "ERROR: ALB hostname not available."
    exit 1
fi

APP_URL="http://$ALB_HOST"

echo "Application URL: $APP_URL"

echo "===== Waiting for Application Availability ====="

AVAILABLE=false

for attempt in $(seq 1 60); do
    if curl -fsS --max-time 10 "$APP_URL/api/health"; then
        AVAILABLE=true
        break
    fi

    sleep 5
done

if [ "$AVAILABLE" != "true" ]; then
    echo "ERROR: Application is not reachable through ALB."
    exit 1
fi

echo
echo "===== Verifying Application Information ====="

curl -fsS --max-time 15 "$APP_URL/api/info" |
    python3 -c '
import json
import sys

data = json.load(sys.stdin)
expected_version = sys.argv[1]

assert data["application"] == "devops-java-app"
assert data["status"] == "RUNNING"
assert data["environment"] == "dev"
assert data["region"] == "us-east-1"

if expected_version:
    assert data["version"] == expected_version

print(json.dumps(data, indent=2))
' "$EXPECTED_VERSION"

echo "===== Verifying Frontend ====="

curl -fsS --max-time 15 "$APP_URL/" >/dev/null

echo "===== Kubernetes Resource Status ====="

kubectl get ingress,services,hpa \
    -n "$NAMESPACE"

kubectl get pods \
    -n "$NAMESPACE" \
    -l "app=$APP_NAME" \
    -o wide

kubectl get targetgroupbindings \
    -n "$NAMESPACE"

echo "===== ALB Verification Passed ====="
echo "Application URL: $APP_URL"
