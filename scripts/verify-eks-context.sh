#!/bin/bash

set -euo pipefail

export AWS_PAGER=""

AWS_REGION="${AWS_REGION:-us-east-1}"
EKS_CLUSTER="${EKS_CLUSTER:-devops-eks-cluster}"

for tool in aws kubectl; do
    command -v "$tool" >/dev/null || {
        echo "ERROR: Missing tool: $tool"
        exit 1
    }
done

cluster_field() {
    aws eks describe-cluster \
        --region "$AWS_REGION" \
        --name "$EKS_CLUSTER" \
        --query "$1" \
        --output text | tr -d '\r'
}

config_field() {
    kubectl config view \
        --raw \
        --minify \
        --flatten \
        -o "jsonpath=$1" | tr -d '\r'
}

echo "===== Verifying EKS Context ====="

STATUS=$(cluster_field 'cluster.status')
EXPECTED_ENDPOINT=$(cluster_field 'cluster.endpoint')
EXPECTED_CA=$(cluster_field 'cluster.certificateAuthority.data')
PRIVATE_ACCESS=$(cluster_field 'cluster.resourcesVpcConfig.endpointPrivateAccess')
PUBLIC_ACCESS=$(cluster_field 'cluster.resourcesVpcConfig.endpointPublicAccess')

[[ "$STATUS" == "ACTIVE" ]] || {
    echo "ERROR: EKS cluster is not ACTIVE."
    exit 1
}

[[ "${PRIVATE_ACCESS,,}" == "true" ]] || {
    echo "ERROR: Private endpoint is disabled."
    exit 1
}

[[ "${PUBLIC_ACCESS,,}" == "false" ]] || {
    echo "ERROR: Public endpoint enabled or unknown."
    exit 1
}

[[ "$EXPECTED_ENDPOINT" == https://* ]] || {
    echo "ERROR: Invalid expected EKS endpoint."
    exit 1
}

EXPECTED_HOST="${EXPECTED_ENDPOINT#https://}"

ACTUAL_ENDPOINT=$(config_field '{.clusters[0].cluster.server}')
ACTUAL_CA=$(config_field '{.clusters[0].cluster.certificate-authority-data}')
ACTUAL_TLS_NAME=$(config_field '{.clusters[0].cluster.tls-server-name}')
INSECURE_TLS=$(config_field '{.clusters[0].cluster.insecure-skip-tls-verify}')

if [[ "${INSECURE_TLS,,}" == "true" ]]; then
    echo "ERROR: Insecure Kubernetes TLS configuration."
    exit 1
fi

if [[ -z "$EXPECTED_CA" ||
      "$EXPECTED_CA" == "None" ||
      "$ACTUAL_CA" != "$EXPECTED_CA" ]]; then
    echo "ERROR: EKS certificate authority mismatch."
    exit 1
fi

if [[ "$ACTUAL_ENDPOINT" == "$EXPECTED_ENDPOINT" ]]; then

    if [[ -n "$ACTUAL_TLS_NAME" &&
          "$ACTUAL_TLS_NAME" != "$EXPECTED_HOST" ]]; then
        echo "ERROR: Unexpected TLS server name."
        exit 1
    fi

    echo "[PASS] Direct private EKS endpoint"

elif [[ "$ACTUAL_ENDPOINT" == "https://127.0.0.1:16443" ]]; then

    if [[ "$ACTUAL_TLS_NAME" != "$EXPECTED_HOST" ]]; then
        echo "ERROR: Invalid SSM tunnel TLS server name."
        exit 1
    fi

    echo "[PASS] Authorized SSM tunnel endpoint"

else
    echo "ERROR: Kubernetes endpoint mismatch."
    exit 1
fi

echo "[PASS] EKS cluster ACTIVE"
echo "[PASS] Private-only endpoint"
echo "[PASS] Certificate authority verified"
echo "[PASS] TLS server identity verified"

MSYS2_ARG_CONV_EXCL='*' kubectl --request-timeout=15s get --raw='/version' >/dev/null

echo "[PASS] Kubernetes API reachable"
