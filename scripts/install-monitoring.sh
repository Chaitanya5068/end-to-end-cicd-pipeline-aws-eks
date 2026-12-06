#!/usr/bin/env bash

set -euo pipefail

# Validate cluster identity before any live Kubernetes operation.
MONITORING_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$MONITORING_SCRIPT_DIR/verify-eks-context.sh"


PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

source "$PROJECT_DIR/monitoring/helm/versions.env"

echo "===== MONITORING INSTALLATION ====="

for tool in kubectl helm; do
    command -v "$tool" >/dev/null || {
        echo "Required tool missing: $tool"
        exit 1
    }
done

echo "Kubernetes context:"
kubectl config current-context

kubectl get nodes

if [[ "$(kubectl auth can-i create customresourcedefinitions.apiextensions.k8s.io)" != "yes" ]]; then
    echo "Cluster administrator permissions required."
    exit 1
fi

kubectl get namespace devops >/dev/null

echo "===== CREATE MONITORING NAMESPACE ====="

kubectl apply \
    -f "$PROJECT_DIR/monitoring/manifests/namespace.yaml"

echo "===== GRAFANA ADMIN SECRET ====="
if ! kubectl -n "$MONITORING_NAMESPACE" get secret devops-grafana-admin >/dev/null 2>&1; then
    python3 - <<'PY' | kubectl create -f -
import json, secrets
print(json.dumps({"apiVersion":"v1","kind":"Secret","metadata":{"name":"devops-grafana-admin","namespace":"monitoring"},"type":"Opaque","stringData":{"admin-user":"admin","admin-password":secrets.token_urlsafe(32)}}))
PY
fi

echo "===== CONFIGURE HELM REPOSITORY ====="

helm repo add prometheus-community \
    https://prometheus-community.github.io/helm-charts \
    --force-update

helm repo update prometheus-community

echo "===== VALIDATE HELM CONFIGURATION ====="

CHART_DIR="$(mktemp -d)"

trap 'rm -rf "$CHART_DIR"' EXIT

helm pull prometheus-community/kube-prometheus-stack \
    --version "$MONITORING_CHART_VERSION" \
    --destination "$CHART_DIR"

CHART_ARCHIVE="$CHART_DIR/kube-prometheus-stack-$MONITORING_CHART_VERSION.tgz"

test -s "$CHART_ARCHIVE"

helm lint "$CHART_ARCHIVE" \
    --kube-version 1.36.0 \
    -f "$PROJECT_DIR/monitoring/helm/kube-prometheus-stack-values.yaml"

echo "===== INSTALL MONITORING STACK ====="

helm upgrade --install "$MONITORING_RELEASE" \
    "$CHART_ARCHIVE" \
    --namespace "$MONITORING_NAMESPACE" \
    --values "$PROJECT_DIR/monitoring/helm/kube-prometheus-stack-values.yaml" \
    --wait \
    --timeout 15m

echo "===== VERIFY CUSTOM RESOURCE DEFINITIONS ====="

for crd in \
    servicemonitors.monitoring.coreos.com \
    prometheusrules.monitoring.coreos.com \
    prometheuses.monitoring.coreos.com \
    alertmanagers.monitoring.coreos.com
do
    kubectl wait \
        --for=condition=Established \
        "crd/$crd" \
        --timeout=180s
done

echo "===== APPLY CUSTOM MONITORING RESOURCES ====="

kubectl apply \
    --dry-run=server \
    -f "$PROJECT_DIR/monitoring/manifests/service-monitor.yaml" \
    -f "$PROJECT_DIR/monitoring/manifests/grafana-dashboard-configmap.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/application-alerts.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/infrastructure-alerts.yaml"

kubectl apply \
    -f "$PROJECT_DIR/monitoring/manifests/service-monitor.yaml" \
    -f "$PROJECT_DIR/monitoring/manifests/grafana-dashboard-configmap.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/application-alerts.yaml" \
    -f "$PROJECT_DIR/monitoring/alerts/infrastructure-alerts.yaml"

echo "===== MONITORING STATUS ====="

helm list -n "$MONITORING_NAMESPACE"

kubectl get pods,services \
    -n "$MONITORING_NAMESPACE"

kubectl get servicemonitors,prometheusrules \
    -n "$MONITORING_NAMESPACE"

echo "Monitoring installation completed."
echo "Run scripts/verify-monitoring.sh after application deployment."
