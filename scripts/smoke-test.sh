#!/bin/bash
set -euo pipefail

EXPECTED_VERSION="${1:?Expected application version is required}"

NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"
LOCAL_PORT="${LOCAL_PORT:-18080}"

TEMP_DIR=$(mktemp -d)
PF_PID=""

cleanup() {
    if [[ -n "$PF_PID" ]]; then
        kill "$PF_PID" 2>/dev/null || true
        wait "$PF_PID" 2>/dev/null || true
    fi

    rm -rf "$TEMP_DIR"
}

trap cleanup EXIT

echo "===== Starting Application Smoke Tests ====="

kubectl port-forward \
    -n "$NAMESPACE" \
    service/"$APP_NAME" \
    "$LOCAL_PORT:80" \
    --address 127.0.0.1 \
    > "$TEMP_DIR/port-forward.log" 2>&1 &

PF_PID=$!

BASE_URL="http://127.0.0.1:$LOCAL_PORT"
READY=false

for attempt in $(seq 1 30); do

    if ! kill -0 "$PF_PID" 2>/dev/null; then
        cat "$TEMP_DIR/port-forward.log"
        exit 1
    fi

    if grep -q "Forwarding from 127.0.0.1:" "$TEMP_DIR/port-forward.log" &&
       curl -fsS --max-time 5 \
        "$BASE_URL/actuator/health/readiness" \
        > "$TEMP_DIR/readiness.json"; then

        READY=true
        break
    fi

    sleep 2

done

if [[ "$READY" != "true" ]]; then
    echo "ERROR: Application is not ready."
    cat "$TEMP_DIR/port-forward.log"
    exit 1
fi

curl -fsS --max-time 10 \
    "$BASE_URL/api/info" \
    > "$TEMP_DIR/info.json"

curl -fsS --max-time 10 \
    "$BASE_URL/api/version" \
    > "$TEMP_DIR/version.json"

curl -fsS --max-time 10 \
    "$BASE_URL/actuator/health/liveness" \
    > "$TEMP_DIR/liveness.json"

python3 - "$TEMP_DIR" "$EXPECTED_VERSION" <<'PYTHON'
import json
import sys
from pathlib import Path

directory = Path(sys.argv[1])
expected_version = sys.argv[2]

def load(name):
    return json.loads((directory / name).read_text())

info = load("info.json")
version = load("version.json")
readiness = load("readiness.json")
liveness = load("liveness.json")

assert info["application"] == "devops-java-app"
assert info["status"] == "RUNNING"
assert info["environment"] == "dev"
assert info["region"] == "us-east-1"
assert info["version"] == expected_version
assert version["version"] == expected_version
assert readiness["status"] == "UP"
assert liveness["status"] == "UP"

print("[PASS] Application information")
print("[PASS] Application version")
print("[PASS] Application readiness")
print("[PASS] Application liveness")
print("[PASS] AWS region and environment")
PYTHON

echo "===== All Smoke Tests Passed ====="
