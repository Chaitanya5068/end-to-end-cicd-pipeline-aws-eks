#!/bin/bash
set -euo pipefail

echo "===== Installing Kustomize ====="

KUSTOMIZE_VERSION="${KUSTOMIZE_VERSION:-v5.8.3}"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

cd "$TEMP_DIR"

ARCHIVE="kustomize_${KUSTOMIZE_VERSION}_linux_amd64.tar.gz"

BASE_URL="https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2F${KUSTOMIZE_VERSION}"

curl --fail --silent --show-error --location \
    "${BASE_URL}/${ARCHIVE}" \
    -o "$ARCHIVE"

curl --fail --silent --show-error --location \
    "${BASE_URL}/checksums.txt" \
    -o checksums.txt

grep -F "$ARCHIVE" checksums.txt > selected-checksum.txt

sha256sum --check selected-checksum.txt

tar -xzf "$ARCHIVE"

sudo install -o root -g root -m 0755 \
    kustomize /usr/local/bin/kustomize

kustomize version

echo "===== Kustomize Installation Completed ====="
