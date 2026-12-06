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
pv=$(kubectl get pv -o name)
pvc=$(kubectl get pvc -A -o name)
[[ -z "$pv" && -z "$pvc" ]] || { echo "Persistent storage exists; review and preserve data first"; exit 1; }
# Refuse unexpected ingress or externally exposed services instead of deleting them.
kubectl get ingress -A -o json | python3 -c 'import json,sys; items=json.load(sys.stdin)["items"]; assert all(x["metadata"]["namespace"]=="devops" and x["metadata"]["name"]=="devops-java-app-ingress" for x in items), "Unexpected ingress"'
kubectl get svc -A -o json | python3 -c 'import json,sys; assert not any(x["spec"]["type"]=="LoadBalancer" for x in json.load(sys.stdin)["items"]), "Unexpected LoadBalancer service"'
# Keep the controller and its IAM permissions alive until all cloud resources disappear.
kubectl -n devops delete ingress devops-java-app-ingress --ignore-not-found=true --wait=true --timeout=600s
for attempt in $(seq 1 60); do
    lb=$(aws elbv2 describe-load-balancers --region "$AWS_REGION" --query "LoadBalancers[?VpcId=='$vpc'].LoadBalancerArn" --output json)
    tg=$(aws elbv2 describe-target-groups --region "$AWS_REGION" --query "TargetGroups[?VpcId=='$vpc'].TargetGroupArn" --output json)
    classic=$(aws elb describe-load-balancers --region "$AWS_REGION" --query "LoadBalancerDescriptions[?VPCId=='$vpc'].LoadBalancerName" --output json)
    if python3 -c 'import sys,json; sys.exit(0 if all(json.loads(x)==[] for x in sys.argv[1:]) else 1)' "$lb" "$tg" "$classic"; then
        break
    fi
    [[ "$attempt" != 60 ]] || { echo "Load balancers or target groups remain; controller retained"; exit 1; }
    sleep 10
done
# The namespace is dedicated to this deployment; no unrelated namespaces are deleted.
monitoring=$(kubectl get namespace monitoring --ignore-not-found -o name)
if [[ -n "$monitoring" ]]; then
    bash scripts/uninstall-monitoring.sh --confirm
    kubectl delete namespace monitoring --wait=true --timeout=600s
fi
kubectl delete namespace devops --ignore-not-found=true --wait=true --timeout=600s
pv=$(kubectl get pv -o name)
pvc=$(kubectl get pvc -A -o name)
[[ -z "$pv" && -z "$pvc" ]] || { echo "Persistent storage remains"; exit 1; }
remaining_ingress=$(kubectl get ingress -A -o name)
[[ -z "$remaining_ingress" ]] || { echo "Ingress remains"; exit 1; }
echo "Cluster cleanup verified; controller retained until Terraform destroys EKS."
