#!/bin/bash
set -euo pipefail
role=${1:?Role ARN required}
[[ "$role" =~ ^arn:aws:iam::[0-9]{12}:role/devops-[a-f0-9]{12}-cluster-autoscaler$ ]] || exit 1
[[ "$role" == *":role/${EKS_CLUSTER%-eks}-cluster-autoscaler" ]] || exit 1
cd "$(dirname "$0")/.."
bash scripts/verify-eks-context.sh
version=$(python3 scripts/aws-sdk.py eks-field "$EKS_CLUSTER" version)
[[ "$version" == 1.36 ]] || { echo "No reviewed autoscaler version for EKS $version"; exit 1; }
helm repo add autoscaler https://kubernetes.github.io/autoscaler --force-update
helm upgrade --install devops-cluster-autoscaler autoscaler/cluster-autoscaler \
    --version 9.61.0 --namespace kube-system \
    -f kubernetes/autoscaler/values.yaml \
    --set-string "autoDiscovery.clusterName=$EKS_CLUSTER" \
    --set-string "awsRegion=$AWS_REGION" \
    --set-string "rbac.serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn=$role" \
    --wait --timeout 10m
kubectl -n kube-system rollout status deployment/devops-cluster-autoscaler --timeout=300s
# Rollout alone cannot establish discovery or AWS authorization.
for attempt in $(seq 1 30); do
    status=$(kubectl -n kube-system get configmap cluster-autoscaler-status --ignore-not-found -o jsonpath='{.data.status}')
    if grep -Fq "NodeGroups:" <<< "$status" && grep -Eq "Health:[[:space:]]+Healthy" <<< "$status" && grep -Fq "${EKS_CLUSTER%-eks}-workers" <<< "$status"; then
        echo "Cluster Autoscaler discovered healthy node group(s)"
        exit 0
    fi
    sleep 10
done
echo "Autoscaler discovery status not verified"
kubectl -n kube-system logs deployment/devops-cluster-autoscaler --tail=80 || true
exit 1
