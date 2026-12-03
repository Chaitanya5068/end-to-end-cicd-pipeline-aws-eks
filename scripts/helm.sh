#!/bin/bash
set -euo pipefail

echo "===== Installing Helm ====="

sudo apt-get install -y curl

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

curl -fsSL \
    https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 \
    -o "$TEMP_DIR/get_helm.sh"

chmod 700 "$TEMP_DIR/get_helm.sh"

bash "$TEMP_DIR/get_helm.sh"

helm version

echo "===== Helm Installation Completed ====="
