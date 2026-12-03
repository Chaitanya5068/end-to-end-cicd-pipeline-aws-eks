#!/bin/bash
set -euo pipefail

echo "===== Installing Trivy ====="

sudo apt-get update
sudo apt-get install -y curl gnupg

sudo install -m 0755 -d /etc/apt/keyrings

curl -fsSL \
    https://aquasecurity.github.io/trivy-repo/deb/public.key | \
    sudo gpg --batch --yes --dearmor \
    -o /etc/apt/keyrings/trivy.gpg

echo "deb [signed-by=/etc/apt/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" | \
    sudo tee /etc/apt/sources.list.d/trivy.list > /dev/null

sudo apt-get update
sudo apt-get install -y trivy

trivy --version

echo "===== Trivy Installation Completed ====="
