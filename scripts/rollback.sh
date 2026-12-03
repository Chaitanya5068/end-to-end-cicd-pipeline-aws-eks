#!/bin/bash
set -euo pipefail

PREVIOUS_REVISION="${1:?Previous deployment revision is required}"

NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"

if ! [[ "$PREVIOUS_REVISION" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: Invalid deployment revision."
    exit 1
fi

echo "===== Checking Previous Revision ====="

kubectl rollout history \
    deployment/"$APP_NAME" \
    -n "$NAMESPACE" \
    --revision="$PREVIOUS_REVISION"

echo "===== Restoring Previous Deployment ====="

kubectl rollout undo \
    deployment/"$APP_NAME" \
    -n "$NAMESPACE" \
    --to-revision="$PREVIOUS_REVISION"

echo "===== Verifying Rollback ====="

kubectl rollout status \
    deployment/"$APP_NAME" \
    -n "$NAMESPACE" \
    --timeout=600s

kubectl get pods \
    -n "$NAMESPACE" \
    -l "app=$APP_NAME" \
    -o wide

echo "===== Rollback Completed ====="
