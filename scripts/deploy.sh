#!/bin/bash
set -euo pipefail

IMAGE_URI="${1:?ECR image URI is required}"
APP_VERSION="${2:?Application version is required}"

AWS_REGION="${AWS_REGION:-us-east-1}"
EKS_CLUSTER="${EKS_CLUSTER:-devops-eks-cluster}"
NAMESPACE="${NAMESPACE:-devops}"
APP_NAME="${APP_NAME:-devops-java-app}"

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

DEPLOY_DIR=$(mktemp -d)
trap 'rm -rf "$DEPLOY_DIR"' EXIT

export KUBECONFIG="${KUBECONFIG:-$PROJECT_DIR/.kube/config}"

mkdir -p "$(dirname "$KUBECONFIG")"

echo "===== Configuring EKS Access ====="

aws eks update-kubeconfig \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --kubeconfig "$KUBECONFIG"

echo "===== Checking Deployment Permissions ====="

kubectl auth can-i create deployments -n "$NAMESPACE"
kubectl auth can-i patch deployments -n "$NAMESPACE"

echo "===== Preparing Kubernetes Manifests ====="

cp -R "$PROJECT_DIR/kubernetes/." "$DEPLOY_DIR/"

cd "$DEPLOY_DIR"

LOGS_BUCKET=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json")).get("logs_bucket_name",""))')
if [[ -n "$LOGS_BUCKET" ]]; then
    kubectl annotate --local -f ingress.yaml \
        "alb.ingress.kubernetes.io/load-balancer-attributes=access_logs.s3.enabled=true,access_logs.s3.bucket=$LOGS_BUCKET,access_logs.s3.prefix=infrastructure/alb" \
        -o yaml > ingress-logging.yaml
    mv ingress-logging.yaml ingress.yaml
fi

kustomize edit set image "$APP_NAME=$IMAGE_URI"

kubectl set env \
    --local \
    -f deployment.yaml \
    "APP_VERSION=$APP_VERSION" \
    -o yaml > deployment-updated.yaml

mv deployment-updated.yaml deployment.yaml

kustomize build . > rendered.yaml

if grep -q 'image: devops-java-app:placeholder' rendered.yaml; then
    echo "ERROR: Placeholder image was not replaced."
    exit 1
fi

echo "===== Validating Deployment ====="

kubectl apply --dry-run=server -f rendered.yaml

echo "===== Checking TargetGroupBinding Permissions ====="

kubectl auth can-i list targetgroupbindings.elbv2.k8s.aws \
    -n "$NAMESPACE"

echo "===== Preparing Service and Ingress ====="

kubectl apply -f configmap.yaml
kubectl apply -f service.yaml
kubectl apply -f ingress.yaml

echo "===== Waiting for ALB TargetGroupBinding ====="

TGB_READY=false

for attempt in $(seq 1 120); do

    if kubectl get targetgroupbindings.elbv2.k8s.aws \
        -n "$NAMESPACE" -o json |
        python3 -c '
import json
import sys

app = sys.argv[1]
items = json.load(sys.stdin).get("items", [])

matched = any(
    item.get("spec", {}).get("serviceRef", {}).get("name") == app
    and item.get("spec", {}).get("targetType") == "ip"
    for item in items
)

sys.exit(0 if matched else 1)
' "$APP_NAME"; then

        TGB_READY=true
        echo "TargetGroupBinding is available."
        break
    fi

    echo "Waiting for TargetGroupBinding: $attempt/120"
    sleep 5

done

if [ "$TGB_READY" != "true" ]; then
    echo "ERROR: TargetGroupBinding was not created."

    kubectl get ingress -n "$NAMESPACE" || true
    kubectl get targetgroupbindings -n "$NAMESPACE" || true

    exit 1
fi

echo "===== Deploying Application ====="

kubectl apply -f rendered.yaml

echo "===== Waiting for Application Rollout ====="

kubectl rollout status \
    deployment/"$APP_NAME" \
    -n "$NAMESPACE" \
    --timeout=600s

kubectl get deployment "$APP_NAME" -n "$NAMESPACE"

kubectl get pods \
    -n "$NAMESPACE" \
    -l "app=$APP_NAME" \
    -o wide

echo "===== Deployment Completed ====="
