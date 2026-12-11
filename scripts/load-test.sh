#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Refuse implicit fallback to a different cluster.
: "${AWS_REGION:?Set the verified deployment region}"
: "${EKS_CLUSTER:?Set the verified deployment cluster}"
bash "$SCRIPT_DIR/verify-eks-context.sh"

NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"

DURATION="${1:-300}"
WORKERS="${2:-10}"

if ! [[ "$DURATION" =~ ^[0-9]+$ ]] ||
   ! [[ "$WORKERS" =~ ^[0-9]+$ ]]; then
    echo "ERROR: Duration and workers must be integers."
    exit 1
fi

if (( DURATION < 30 || DURATION > 600 )); then
    echo "ERROR: Duration must be between 30 and 600 seconds."
    exit 1
fi

if (( WORKERS < 1 || WORKERS > 30 )); then
    echo "ERROR: Workers must be between 1 and 30."
    exit 1
fi

[[ "$NAMESPACE" == "devops" && "$APP_NAME" == "devops-java-app" ]] || {
    echo "ERROR: Only the project application may be load tested."
    exit 1
}
LOAD_POD="devops-load-$(date +%s)-$"

cleanup() {
    echo "===== Removing Load Generator ====="

    kubectl delete pod "$LOAD_POD" \
        -n "$NAMESPACE" \
        --ignore-not-found \
        --wait=false || true
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "===== Initial HPA Status ====="

kubectl get hpa -n "$NAMESPACE"

kubectl top pods -n "$NAMESPACE"

echo "===== Starting Controlled Load Test ====="

kubectl run "$LOAD_POD" \
    -n "$NAMESPACE" \
    --image=busybox:1.37 \
    --restart=Never \
    --override-type=strategic \
    --overrides="{\"spec\":{\"automountServiceAccountToken\":false,\"activeDeadlineSeconds\":720,\"containers\":[{\"name\":\"$LOAD_POD\",\"resources\":{\"requests\":{\"cpu\":\"100m\",\"memory\":\"32Mi\"},\"limits\":{\"cpu\":\"500m\",\"memory\":\"128Mi\"}}}]}}" \
    --command -- sh -c "
        for i in \$(seq 1 $WORKERS); do
            (
                while true; do
                    wget -q -T 5 -O /dev/null \
                        http://$APP_NAME.$NAMESPACE.svc.cluster.local/api/info
                    sleep 0.05
                done
            ) &
        done

        sleep $DURATION
        kill \$(jobs -p) 2>/dev/null || true
    "

kubectl wait \
    --for=condition=Ready \
    pod/"$LOAD_POD" \
    -n "$NAMESPACE" \
    --timeout=120s

echo "===== Monitoring HPA ====="

END_TIME=$(( $(date +%s) + DURATION ))

while (( $(date +%s) < END_TIME )); do

    date -u

    kubectl get hpa -n "$NAMESPACE"

    kubectl top pods \
        -n "$NAMESPACE" \
        -l "app=$APP_NAME" || true

    kubectl get deployment "$APP_NAME" \
        -n "$NAMESPACE"

    sleep 15
done

echo "===== Load Test Completed ====="

kubectl get hpa -n "$NAMESPACE"

echo "HPA scale-down may take several minutes."
