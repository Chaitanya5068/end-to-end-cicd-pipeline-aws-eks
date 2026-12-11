#!/bin/bash
set -euo pipefail
[[ "${1:-}" == --confirm ]] || { echo "Usage: test-node-scaling.sh --confirm (may add paid nodes)"; exit 1; }
cd "$(dirname "$0")/.."
bash scripts/verify-eks-context.sh
namespace=devops-autoscaler-test
existing=$(kubectl get namespace "$namespace" --ignore-not-found -o name)
[[ -z "$existing" ]] || { echo "Test namespace exists; review before retry"; exit 1; }
kubectl create namespace "$namespace"
cleanup() { kubectl delete namespace "$namespace" --wait=true --timeout=300s; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# Three 1-CPU requests cannot normally fit on the two existing 2-vCPU nodes
# alongside platform workloads; use a finite-duration pause workload.
kubectl -n "$namespace" apply -f - <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: capacity-probe
spec:
  replicas: 3
  selector:
    matchLabels:
      app: capacity-probe
  template:
    metadata:
      labels:
        app: capacity-probe
    spec:
      containers:
        - name: pause
          image: registry.k8s.io/pause:3.10
          resources:
            requests:
              cpu: "1"
              memory: 64Mi
            limits:
              cpu: "1"
              memory: 64Mi
YAML
kubectl -n "$namespace" rollout status deployment/capacity-probe --timeout=900s
kubectl get nodes
kubectl -n kube-system get configmap cluster-autoscaler-status -o yaml
echo "Probe ready; cleanup follows. Verify actual scale-up and subsequent scale-down separately."
