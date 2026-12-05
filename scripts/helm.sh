#!/bin/bash
set -euo pipefail

echo "===== Installing Helm ====="

HELM_VERSION="${HELM_VERSION:-v3.22.1}"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

cd "$TEMP_DIR"

ARCHIVE="helm-${HELM_VERSION}-linux-amd64.tar.gz"
BASE_URL="https://get.helm.sh"

curl -fsSL --retry 3 \
    "${BASE_URL}/${ARCHIVE}" \
    -o "$ARCHIVE"

curl -fsSL --retry 3 \
    "${BASE_URL}/${ARCHIVE}.sha256sum" \
    -o "${ARCHIVE}.sha256sum"

sha256sum --check "${ARCHIVE}.sha256sum"

tar -xzf "$ARCHIVE"

sudo install -o root -g root -m 0755 \
    linux-amd64/helm /usr/local/bin/helm

helm version --short

echo "===== Helm Installation Completed ====="
