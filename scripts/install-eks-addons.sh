#!/bin/bash

set -euo pipefail

export AWS_PAGER=""

AWS_REGION="${AWS_REGION:-us-east-1}"
EKS_CLUSTER="${EKS_CLUSTER:-devops-eks-cluster}"

ALB_CHART_VERSION="3.7.0"
METRICS_CHART_VERSION="3.14.0"

VPC_ID="${1:?Usage: install-eks-addons.sh VPC_ID ALB_ROLE_ARN}"
ALB_ROLE_ARN="${2:?ALB controller IAM role ARN is required}"

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADDONS_DIR="$PROJECT_DIR/kubernetes/addons"

echo "===== Checking Required Tools ====="

for tool in aws kubectl helm; do
    command -v "$tool" >/dev/null || {
        echo "ERROR: Missing required tool: $tool"
        exit 1
    }
done

echo "===== Verifying AWS Identity ====="

aws sts get-caller-identity



echo "===== Validating EKS Cluster Configuration ====="

CLUSTER_STATUS=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.status' \
    --output text | tr -d '\r')

CLUSTER_VPC=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.resourcesVpcConfig.vpcId' \
    --output text | tr -d '\r')

PRIVATE_ACCESS=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.resourcesVpcConfig.endpointPrivateAccess' \
    --output text | tr -d '\r')

PUBLIC_ACCESS=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.resourcesVpcConfig.endpointPublicAccess' \
    --output text | tr -d '\r')

[[ "$CLUSTER_STATUS" == "ACTIVE" ]] || {
    echo "ERROR: EKS cluster is not ACTIVE."
    exit 1
}

[[ "$CLUSTER_VPC" == "$VPC_ID" ]] || {
    echo "ERROR: EKS VPC ID mismatch."
    exit 1
}

[[ "${PRIVATE_ACCESS,,}" == "true" ]] || {
    echo "ERROR: Private endpoint is disabled."
    exit 1
}

[[ "${PUBLIC_ACCESS,,}" == "false" ]] || {
    echo "ERROR: Public endpoint is enabled or unknown."
    exit 1
}

echo "[PASS] EKS cluster is ACTIVE."
echo "[PASS] EKS VPC ID verified."
echo "[PASS] Private-only endpoint verified."

EXPECTED_ENDPOINT=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.endpoint' \
    --output text | tr -d '\r')

ACTUAL_ENDPOINT=$(kubectl config view \
    --minify \
    -o jsonpath='{.clusters[0].cluster.server}' | tr -d '\r')

echo "===== Validating Secure EKS Connectivity ====="

EXPECTED_HOST="${EXPECTED_ENDPOINT#https://}"

EXPECTED_CA=$(aws eks describe-cluster \
    --region "$AWS_REGION" \
    --name "$EKS_CLUSTER" \
    --query 'cluster.certificateAuthority.data' \
    --output text | tr -d '\r')

ACTUAL_CA=$(kubectl config view \
    --raw \
    --minify \
    --flatten \
    -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | tr -d '\r')

ACTUAL_TLS_NAME=$(kubectl config view \
    --minify \
    -o jsonpath='{.clusters[0].cluster.tls-server-name}' | tr -d '\r')

INSECURE_TLS=$(kubectl config view \
    --minify \
    -o jsonpath='{.clusters[0].cluster.insecure-skip-tls-verify}' | tr -d '\r')

if [ "$INSECURE_TLS" = "true" ]; then
    echo "ERROR: Insecure TLS configuration is not allowed."
    exit 1
fi

if [ -z "$EXPECTED_CA" ] || \
   [ "$EXPECTED_CA" = "None" ] || \
   [ "$EXPECTED_CA" != "$ACTUAL_CA" ]; then
    echo "ERROR: EKS certificate authority does not match."
    exit 1
fi

if [ "$EXPECTED_ENDPOINT" = "$ACTUAL_ENDPOINT" ]; then

    if [ -n "$ACTUAL_TLS_NAME" ] && \
       [ "$ACTUAL_TLS_NAME" != "$EXPECTED_HOST" ]; then
        echo "ERROR: Unexpected TLS server name."
        exit 1
    fi

    echo "[PASS] Direct EKS endpoint verified."

elif [ "$ACTUAL_ENDPOINT" = "https://127.0.0.1:16443" ]; then

    if [ "$ACTUAL_TLS_NAME" != "$EXPECTED_HOST" ]; then
        echo "ERROR: SSM tunnel TLS server name does not match."
        exit 1
    fi

    echo "[PASS] Secure SSM tunnel endpoint verified."

else

    echo "ERROR: Unexpected Kubernetes endpoint."
    echo "Expected: $EXPECTED_ENDPOINT"
    echo "Actual:   $ACTUAL_ENDPOINT"
    exit 1

fi

echo "[PASS] EKS certificate authority verified."
echo "[PASS] TLS verification enabled."

echo "===== Verifying Kubernetes Access ====="

kubectl --request-timeout=15s cluster-info

kubectl --request-timeout=15s auth can-i create namespaces
kubectl --request-timeout=15s auth can-i create clusterroles
kubectl --request-timeout=15s auth can-i create customresourcedefinitions.apiextensions.k8s.io

echo "===== Checking Worker Nodes ====="

kubectl get nodes -o wide

kubectl wait \
    --for=condition=Ready \
    nodes --all \
    --timeout=300s

echo "===== Configuring Helm Repositories ====="

helm repo add eks \
    https://aws.github.io/eks-charts \
    --force-update

helm repo add metrics-server \
    https://kubernetes-sigs.github.io/metrics-server/ \
    --force-update

helm repo update

echo "===== Installing AWS Load Balancer Controller ====="

helm upgrade --install aws-load-balancer-controller \
    eks/aws-load-balancer-controller \
    --namespace kube-system \
    --version "$ALB_CHART_VERSION" \
    --values "$ADDONS_DIR/alb-controller-values.yaml" \
    --set clusterName="$EKS_CLUSTER" \
    --set region="$AWS_REGION" \
    --set vpcId="$VPC_ID" \
    --set-string "serviceAccount.annotations.eks\.amazonaws\.com/role-arn=$ALB_ROLE_ARN" \
    --wait \
    --timeout 10m

kubectl rollout status \
    deployment/aws-load-balancer-controller \
    -n kube-system \
    --timeout=300s

kubectl wait \
    --for=condition=Established \
    crd/targetgroupbindings.elbv2.k8s.aws \
    --timeout=120s

echo "===== Verifying Controller Service Account ====="

ACTUAL_ROLE_ARN=$(kubectl get serviceaccount \
    aws-load-balancer-controller \
    -n kube-system \
    -o jsonpath='{.metadata.annotations.eks\.amazonaws\.com/role-arn}' \
    | tr -d '\r')

if [ "$ACTUAL_ROLE_ARN" != "$ALB_ROLE_ARN" ]; then
    echo "ERROR: IRSA role annotation mismatch."
    exit 1
fi

echo "[PASS] ALB controller IRSA annotation verified."

echo "===== Configuring ALB IngressClass ====="

if ! kubectl get ingressclass alb >/dev/null 2>&1; then
    kubectl apply -f "$ADDONS_DIR/ingressclass.yaml"
fi

CONTROLLER=$(kubectl get ingressclass alb \
    -o jsonpath='{.spec.controller}' | tr -d '\r')

if [ "$CONTROLLER" != "ingress.k8s.aws/alb" ]; then
    echo "ERROR: Incorrect ALB IngressClass controller."
    exit 1
fi

echo "===== Installing Metrics Server ====="

helm upgrade --install metrics-server \
    metrics-server/metrics-server \
    --namespace kube-system \
    --version "$METRICS_CHART_VERSION" \
    --values "$ADDONS_DIR/metrics-server-values.yaml" \
    --wait \
    --timeout 10m

kubectl rollout status \
    deployment/metrics-server \
    -n kube-system \
    --timeout=300s

kubectl wait \
    --for=condition=Available \
    apiservice/v1beta1.metrics.k8s.io \
    --timeout=300s

echo "===== Creating Application Namespace ====="

kubectl apply -f "$PROJECT_DIR/kubernetes/namespace.yaml"

echo "===== Configuring Jenkins RBAC ====="

kubectl apply -f "$ADDONS_DIR/jenkins-rbac.yaml"

echo "===== Add-on Installation Summary ====="

helm list -n kube-system

kubectl get deployments \
    -n kube-system \
    aws-load-balancer-controller metrics-server

kubectl get ingressclass alb

kubectl get namespace devops --show-labels

kubectl get role,rolebinding -n devops

echo "===== Verifying Resource Metrics ====="

for attempt in $(seq 1 30); do
    if kubectl top nodes; then
        echo "===== EKS Add-ons Installed Successfully ====="
        exit 0
    fi

    sleep 10
done

echo "ERROR: Resource metrics are not available."
exit 1
