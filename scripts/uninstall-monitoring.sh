#!/usr/bin/env bash

set -euo pipefail

if [[ "${1:-}" != "--confirm" ]]; then
    echo "Usage: uninstall-monitoring.sh --confirm"
    exit 1
fi

# Validate cluster identity before any live Kubernetes operation.
MONITORING_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$MONITORING_SCRIPT_DIR/verify-eks-context.sh"


PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

source "$PROJECT_DIR/monitoring/helm/versions.env"



echo "===== MONITORING CLEANUP ====="

kubectl config current-context

namespace=$(kubectl get namespace "$MONITORING_NAMESPACE" --ignore-not-found -o name)
if [[ -z "$namespace" ]]; then
    echo "Monitoring namespace already absent."
    exit 0
fi

echo "===== DELETE CUSTOM MONITORING RESOURCES ====="

kubectl delete \
    -f "$PROJECT_DIR/monitoring/manifests/service-monitor.yaml" \
    -f "$PROJECT_DIR/monitoring/manifests/grafana-dashboard-configmap.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/application-alerts.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/infrastructure-alerts.yaml" \
    --ignore-not-found=true

echo "===== UNINSTALL HELM RELEASE ====="

# A failed Helm query is not evidence that the release is absent.
releases=$(helm list --all -n "$MONITORING_NAMESPACE" --filter "^$MONITORING_RELEASE$" -o json)
if python3 -c 'import json,sys; items=json.load(sys.stdin); sys.exit(0 if items else 1)' <<< "$releases"; then
    helm uninstall "$MONITORING_RELEASE" \
        -n "$MONITORING_NAMESPACE" \
        --wait \
        --timeout 10m
else
    # Validate the JSON independently; malformed output must not be ignored.
    python3 -c 'import json,sys; assert json.load(sys.stdin) == []' <<< "$releases"
fi

echo "===== REMAINING MONITORING RESOURCES ====="

kubectl get pods,services,pvc \
    -n "$MONITORING_NAMESPACE"

echo "Monitoring cleanup completed."
echo "Namespace and shared CRDs intentionally retained."
echo "Application and EKS infrastructure remain unchanged."
