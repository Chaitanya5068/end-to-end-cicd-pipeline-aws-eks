#!/bin/bash
set -euo pipefail
export AWS_PAGER=""
[[ "$#" == 4 && "$1" == "--confirm" ]] || { echo "Explicit confirmation, region, cluster and VPC required"; exit 1; }
export AWS_REGION="$2" EKS_CLUSTER="$3" KUBECONFIG=/root/.kube/config
vpc="$4"
[[ "$EKS_CLUSTER" =~ ^devops-[a-f0-9]{12}-eks$ && "$vpc" =~ ^vpc-[a-f0-9]+$ ]] || { echo "Unexpected deployment identity"; exit 1; }
cd "$(dirname "$0")/.."
# Do not mutate resources while initialization is still running.
timeout 600 cloud-init status --wait
bash scripts/verify-eks-context.sh
actual_vpc=$(aws eks describe-cluster --region "$AWS_REGION" --name "$EKS_CLUSTER" --query cluster.resourcesVpcConfig.vpcId --output text)
[[ "$actual_vpc" == "$vpc" ]] || { echo "VPC mismatch"; exit 1; }
# This demo has no persistent storage. Stop for operator review rather than delete data.
[[ "$(kubectl get pv -o name)" == "" && "$(kubectl get pvc -A -o name)" == "" ]] || { echo "Persistent storage exists; review and preserve data first"; exit 1; }
# Refuse unexpected ingress or externally exposed services instead of deleting them.
kubectl get ingress -A -o json | python3 -c 'import json,sys; items=json.load(sys.stdin)["items"]; assert all(x["metadata"]["namespace"]=="devops" and x["metadata"]["name"]=="devops-java-app-ingress" for x in items), "Unexpected ingress"'
kubectl get svc -A -o json | python3 -c 'import json,sys; assert not any(x["spec"]["type"]=="LoadBalancer" for x in json.load(sys.stdin)["items"]), "Unexpected LoadBalancer service"'
# Keep the controller and its IAM permissions alive until all cloud resources disappear.
kubectl -n devops delete ingress devops-java-app-ingress --ignore-not-found=true --wait=true --timeout=600s
for attempt in $(seq 1 60); do
    lb=$(aws elbv2 describe-load-balancers --region "$AWS_REGION" --query "LoadBalancers[?VpcId=='$vpc'].LoadBalancerArn" --output json)
    tg=$(aws elbv2 describe-target-groups --region "$AWS_REGION" --query "TargetGroups[?VpcId=='$vpc'].TargetGroupArn" --output json)
    classic=$(aws elb describe-load-balancers --region "$AWS_REGION" --query "LoadBalancerDescriptions[?VPCId=='$vpc'].LoadBalancerName" --output json)
    if printf '%s\n%s\n%s\n' "$lb" "$tg" "$classic" | python3 -c 'import sys,json; d=json.JSONDecoder(); s=sys.stdin.read().strip(); results=[]; exec("while s:\n v,i=d.raw_decode(s); results.append(v); s=s[i:].strip()"); sys.exit(0 if results==[[],[],[]] else 1)'; then
        break
    fi
    [[ "$attempt" != 60 ]] || { echo "Load balancers or target groups remain; controller retained"; exit 1; }
    sleep 10
done
# The namespace is dedicated to this deployment; no unrelated namespaces are deleted.
if [[ -n "$(kubectl get namespace monitoring --ignore-not-found -o name)" ]]; then
    bash scripts/uninstall-monitoring.sh --confirm
    kubectl delete namespace monitoring --wait=true --timeout=600s
fi
kubectl delete namespace devops --ignore-not-found=true --wait=true --timeout=600s
[[ "$(kubectl get pv -o name)" == "" && "$(kubectl get pvc -A -o name)" == "" ]] || { echo "Persistent storage remains"; exit 1; }
[[ "$(kubectl get ingress -A -o name)" == "" ]] || { echo "Ingress remains"; exit 1; }
echo "Cluster cleanup verified; controller retained until Terraform destroys EKS."
