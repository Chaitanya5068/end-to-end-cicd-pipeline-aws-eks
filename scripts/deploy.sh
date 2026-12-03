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
