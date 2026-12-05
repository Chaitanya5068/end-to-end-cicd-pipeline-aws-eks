#!/bin/bash

set -euo pipefail

EXPECTED_VERSION="${1:?Usage: verify-alb.sh EXPECTED_VERSION}"

NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"
INGRESS_NAME="${INGRESS_NAME:-devops-java-app-ingress}"
AWS_REGION="${AWS_REGION:-us-east-1}"
APP_ENVIRONMENT="${APP_ENVIRONMENT:-dev}"

DNS_ATTEMPTS=120
HEALTH_ATTEMPTS=60
REQUIRED_SUCCESSES=5
RETRY_DELAY=5

for tool in kubectl curl python3; do
    command -v "$tool" >/dev/null || {
        echo "ERROR: Missing required tool: $tool"
        exit 1
    }
done

TEMP_DIR=$(mktemp -d)

cleanup() {
    rm -rf "$TEMP_DIR"
}

trap cleanup EXIT

diagnostics() {
    echo "===== Deployment Diagnostics ====="

    kubectl --request-timeout=15s get \
        deployment,service,ingress,pods \
        -n "$NAMESPACE" -o wide || true

    kubectl --request-timeout=15s describe ingress \
        "$INGRESS_NAME" \
        -n "$NAMESPACE" || true

    kubectl --request-timeout=15s get events \
        -n "$NAMESPACE" \
        --sort-by=.metadata.creationTimestamp || true
}

echo "===== Waiting for ALB DNS ====="

ALB_HOST=""

for ((attempt=1; attempt<=DNS_ATTEMPTS; attempt++)); do

    ALB_HOST=$(kubectl --request-timeout=15s get ingress \
        "$INGRESS_NAME" \
        -n "$NAMESPACE" \
        -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' \
        2>/dev/null | tr -d '\r' || true)

    if [[ -n "$ALB_HOST" ]]; then
        break
    fi

    echo "Waiting for ALB hostname: $attempt/$DNS_ATTEMPTS"
    sleep "$RETRY_DELAY"
done

if [[ -z "$ALB_HOST" ]]; then
    echo "ERROR: ALB hostname not available."
    diagnostics
    exit 1
fi

if [[ ! "$ALB_HOST" =~ ^[a-zA-Z0-9.-]+$ ]]; then
    echo "ERROR: Invalid ALB hostname."
    exit 1
fi

BASE_URL="http://$ALB_HOST"

echo "ALB URL: $BASE_URL"
echo "Expected version: $EXPECTED_VERSION"

echo "===== Verifying Application Through ALB ====="

consecutive=0

for ((attempt=1; attempt<=HEALTH_ATTEMPTS; attempt++)); do

    if curl --fail --silent --show-error \
        --connect-timeout 5 \
        --max-time 10 \
        "$BASE_URL/api/health" \
        -o "$TEMP_DIR/health.json" && \
       curl --fail --silent --show-error \
        --connect-timeout 5 \
        --max-time 10 \
        "$BASE_URL/api/info" \
        -o "$TEMP_DIR/info.json" && \
       curl --fail --silent --show-error \
        --connect-timeout 5 \
        --max-time 10 \
        "$BASE_URL/api/version" \
        -o "$TEMP_DIR/version.json" && \
       curl --fail --silent --show-error \
        --connect-timeout 5 \
        --max-time 10 \
        "$BASE_URL/" \
        -o "$TEMP_DIR/index.html"; then

        if python3 - \
            "$TEMP_DIR" \
            "$EXPECTED_VERSION" \
            "$APP_NAME" \
            "$APP_ENVIRONMENT" \
            "$AWS_REGION" <<'PYTHON'
import json
import sys
from pathlib import Path

directory = Path(sys.argv[1])
expected_version = sys.argv[2]
expected_app = sys.argv[3]
expected_environment = sys.argv[4]
expected_region = sys.argv[5]

try:
    health = json.loads(
        (directory / "health.json").read_text()
    )

    info = json.loads(
        (directory / "info.json").read_text()
    )

    version = json.loads(
        (directory / "version.json").read_text()
    )

    assert health.get("status") == "UP"
    assert info.get("status") == "RUNNING"
    assert info.get("application") == expected_app
    assert info.get("environment") == expected_environment
    assert info.get("region") == expected_region
    assert info.get("version") == expected_version
    assert version.get("version") == expected_version
    assert (directory / "index.html").stat().st_size > 0

    print("[PASS] ALB application response verified")

except Exception as exc:
    print("Application verification pending:", repr(exc))
    sys.exit(1)
PYTHON
        then
            consecutive=$((consecutive + 1))
        else
            consecutive=0
        fi
    else
        consecutive=0
    fi

    echo "Attempt: $attempt/$HEALTH_ATTEMPTS"
    echo "Consecutive successes: $consecutive/$REQUIRED_SUCCESSES"

    if (( consecutive >= REQUIRED_SUCCESSES )); then
        echo "===== ALB Verification Successful ====="
        echo "Application URL: $BASE_URL"
        echo "Application version: $EXPECTED_VERSION"

        kubectl get deployment,pods,service,ingress \
            -n "$NAMESPACE" -o wide

        exit 0
    fi

    sleep "$RETRY_DELAY"
done

echo "ERROR: ALB did not return consistent healthy responses."

diagnostics
exit 1
