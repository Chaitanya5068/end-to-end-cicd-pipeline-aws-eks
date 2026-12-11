#!/bin/bash
set -euo pipefail
export AWS_PAGER=""
[[ "$#" == 4 && "$1" == "--confirm" ]] || { echo "Explicit confirmation, region, cluster and VPC required"; exit 1; }
export AWS_REGION="$2" EKS_CLUSTER="$3" KUBECONFIG=/root/.kube/config
vpc="$4"
[[ "$EKS_CLUSTER" =~ ^devops-[a-f0-9]{12}-eks$ && "$vpc" =~ ^vpc-[a-f0-9]+$ ]] || { echo "Unexpected deployment identity"; exit 1; }
cd "$(dirname "$0")/.."
# Do not mutate resources while initialization is still running.
# A historical user-data error is not an active initializer. Keep the
# exception narrow: timeout, unknown status, and active services fail closed.
if timeout 600 cloud-init status --wait; then
    :
else
    wait_status=$?
    [[ "$wait_status" == 1 || "$wait_status" == 2 ]] || { echo "Cloud-init wait failed or timed out"; exit 1; }
    status=$(cloud-init status --long 2>&1 || true)
    grep -qx 'extended_status: error - done' <<< "$status" || { echo "Cloud-init has not safely completed"; exit 1; }
    [[ "$(systemctl show cloud-final.service -p ActiveState --value)" == failed ]] || { echo "Cloud-final not in expected failed terminal state"; exit 1; }
    [[ "$(systemctl show cloud-final.service -p SubState --value)" == failed ]] || { echo "Cloud-final has not safely completed"; exit 1; }
    echo "Historical cloud-init failure detected; checking recovered cluster"
fi
# Hold the same lock used by bootstrap until cleanup finishes.
exec 9>/run/devops-bootstrap.lock
flock -n 9 || { echo "Bootstrap still running"; exit 1; }
bash scripts/verify-eks-context.sh
actual_vpc=$(python3 scripts/aws-sdk.py eks-field "$EKS_CLUSTER" resourcesVpcConfig.vpcId)
[[ "$actual_vpc" == "$vpc" ]] || { echo "VPC mismatch"; exit 1; }
# This demo has no persistent storage. Stop for operator review rather than delete data.
pv=$(kubectl get pv -o name)
pvc=$(kubectl get pvc -A -o name)
[[ -z "$pv" && -z "$pvc" ]] || { echo "Persistent storage exists; review and preserve data first"; exit 1; }
# Refuse unexpected ingress or externally exposed services instead of deleting them.
kubectl get ingress -A -o json | python3 -c 'import json,sys; items=json.load(sys.stdin)["items"]; assert all(x["metadata"]["namespace"]=="devops" and x["metadata"]["name"]=="devops-java-app-ingress" for x in items), "Unexpected ingress"'
kubectl get svc -A -o json | python3 -c 'import json,sys; assert not any(x["spec"]["type"]=="LoadBalancer" for x in json.load(sys.stdin)["items"]), "Unexpected LoadBalancer service"'
probe=$(kubectl get namespace devops-autoscaler-test --ignore-not-found -o name)
[[ -z "$probe" ]] || { echo "Remove the authorized scaling test workload before cleanup"; exit 1; }
# Stop the deployment-specific autoscaler before removing workloads.
autoscaler=$(kubectl -n kube-system get deployment devops-cluster-autoscaler --ignore-not-found -o name)
if [[ -n "$autoscaler" ]]; then
    kubectl -n kube-system scale deployment/devops-cluster-autoscaler --replicas=0
    kubectl -n kube-system rollout status deployment/devops-cluster-autoscaler --timeout=300s
fi
# Keep the controller and its IAM permissions alive until all cloud resources disappear.
application=$(kubectl get namespace devops --ignore-not-found -o name)
if [[ -n "$application" ]]; then
    kubectl -n devops delete ingress devops-java-app-ingress --ignore-not-found=true --wait=true --timeout=600s
fi
for attempt in $(seq 1 60); do
    remaining=$(python3 scripts/aws-sdk.py vpc-load-balancers "$vpc")
    if [[ "$remaining" == "[]" ]]; then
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
for namespace in devops monitoring; do
    remaining_namespace=$(kubectl get namespace "$namespace" --ignore-not-found -o name)
    [[ -z "$remaining_namespace" ]] || { echo "Namespace remains: $namespace"; exit 1; }
done
remaining=$(python3 scripts/aws-sdk.py vpc-load-balancers "$vpc")
[[ "$remaining" == "[]" ]] || { echo "Load balancers or target groups remain"; exit 1; }
pv=$(kubectl get pv -o name)
pvc=$(kubectl get pvc -A -o name)
[[ -z "$pv" && -z "$pvc" ]] || { echo "Persistent storage remains"; exit 1; }
remaining_ingress=$(kubectl get ingress -A -o name)
[[ -z "$remaining_ingress" ]] || { echo "Ingress remains"; exit 1; }
echo "Cluster cleanup verified; controller retained until Terraform destroys EKS."
