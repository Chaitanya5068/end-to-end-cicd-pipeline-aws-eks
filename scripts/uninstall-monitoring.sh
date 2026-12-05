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

if ! kubectl get namespace "$MONITORING_NAMESPACE" >/dev/null; then
    echo "Monitoring namespace does not exist."
    exit 1
fi

echo "===== DELETE CUSTOM MONITORING RESOURCES ====="

kubectl delete \
    -f "$PROJECT_DIR/monitoring/manifests/service-monitor.yaml" \
    -f "$PROJECT_DIR/monitoring/manifests/grafana-dashboard-configmap.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/application-alerts.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/infrastructure-alerts.yaml" \
    --ignore-not-found=true

echo "===== UNINSTALL HELM RELEASE ====="

if helm status "$MONITORING_RELEASE" \
    -n "$MONITORING_NAMESPACE" >/dev/null 2>&1
then
    helm uninstall "$MONITORING_RELEASE" \
        -n "$MONITORING_NAMESPACE" \
        --wait \
        --timeout 10m
fi

echo "===== REMAINING MONITORING RESOURCES ====="

kubectl get pods,services,pvc \
    -n "$MONITORING_NAMESPACE"

echo "Monitoring cleanup completed."
echo "Namespace and shared CRDs intentionally retained."
echo "Application and EKS infrastructure remain unchanged."
