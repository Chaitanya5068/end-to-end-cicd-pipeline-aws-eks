#!/bin/bash
set -euo pipefail

echo "===== DEVOPS TOOLS VERIFICATION ====="

echo "===== Java ====="
java -version

echo "===== Maven ====="
mvn -version

echo "===== Git ====="
git --version

echo "===== Docker ====="
docker --version
sudo systemctl is-active docker

echo "===== Jenkins ====="
sudo systemctl is-active jenkins

echo "===== Jenkins Docker Access ====="
sudo -u jenkins docker info --format '{{.ServerVersion}}'

echo "===== AWS CLI ====="
aws --version

echo "===== kubectl ====="
kubectl version --client

echo "===== Helm ====="
helm version

echo "===== Kustomize ====="
kustomize version

echo "===== Trivy ====="
trivy --version

echo "===== SonarQube ====="
sudo docker inspect \
    --format '{{.State.Status}}' sonarqube

echo "===== Listening Ports ====="
sudo ss -tulnp

echo "===== Python ====="
python3 --version

echo "===== VERIFICATION COMPLETED ====="
