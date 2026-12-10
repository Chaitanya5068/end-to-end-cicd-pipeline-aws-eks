#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=========================================="
echo " End-to-End CI/CD Pipeline on AWS EKS"
echo " Region: $(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json"))["aws_region"])')"
echo " Automated DevOps Environment Setup"
echo "=========================================="

export DEBIAN_FRONTEND=noninteractive

sudo apt-get update
sudo apt-get install -y \
    curl wget unzip ca-certificates gnupg python3 python3-boto3

SCRIPTS=(
    "java.sh"
    "maven.sh"
    "git.sh"
    "docker.sh"
    "jenkins.sh"
    "install-ec2-logging.sh"
    "kubectl.sh"
    "helm.sh"
    "kustomize.sh"
    "sonarqube.sh"
    "trivy.sh"
    "configure-jenkins.sh"
    "verify.sh"
)

for script in "${SCRIPTS[@]}"; do

    echo ""
    echo "===== Executing $script ====="

    if bash "$SCRIPT_DIR/$script"; then
        :
    else
        status=$?
        echo "Installation step failed: $script (exit $status)" >&2
        exit "$status"
    fi

    echo "===== Completed $script ====="

done

echo ""
echo "=========================================="
echo " DevOps Environment Setup Completed"
echo "=========================================="
