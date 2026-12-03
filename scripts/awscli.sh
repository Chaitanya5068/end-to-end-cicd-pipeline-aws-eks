#!/bin/bash
set -euo pipefail

echo "===== Installing AWS CLI v2 ====="

sudo apt-get update
sudo apt-get install -y curl unzip

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

curl -fsSL \
    "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" \
    -o "$TEMP_DIR/awscliv2.zip"

unzip -q "$TEMP_DIR/awscliv2.zip" -d "$TEMP_DIR"

sudo "$TEMP_DIR/aws/install" --update

aws --version

echo "===== AWS CLI Installation Completed ====="
