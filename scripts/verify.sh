#!/bin/bash
set -euo pipefail

echo "===== DEVOPS TOOLS VERIFICATION ====="

java -version
mvn -version
git --version
docker --version
aws --version
kubectl version --client
helm version --short
kustomize version
trivy --version
python3 --version

echo "===== Docker Service ====="

sudo systemctl is-active docker
sudo docker info --format '{{.ServerVersion}}'

echo "===== Jenkins Service ====="

sudo systemctl is-active jenkins

echo "===== Jenkins Docker Permissions ====="

sudo -u jenkins docker info --format '{{.ServerVersion}}'

echo "===== Jenkins AWS Authentication ====="

sudo -u jenkins -H aws sts get-caller-identity \
    --region us-east-1 \
    --query Arn \
    --output text

echo "===== SSM Agent ====="

if systemctl is-active --quiet amazon-ssm-agent; then
    echo "[PASS] SSM system service active"
elif systemctl is-active --quiet snap.amazon-ssm-agent.amazon-ssm-agent; then
    echo "[PASS] SSM Snap service active"
else
    echo "ERROR: SSM agent is not active."
    exit 1
fi

echo "===== Jenkins HTTP Readiness ====="

JENKINS_READY=false

for attempt in $(seq 1 60); do

    HTTP_CODE=$(curl -s --max-time 5 \
        -o /dev/null \
        -w '%{http_code}' \
        http://127.0.0.1:8080/login || true)

    case "$HTTP_CODE" in
        200|302|403)
            JENKINS_READY=true
            break
            ;;
    esac

    echo "Waiting for Jenkins: $attempt/60"
    sleep 5

done

if [ "$JENKINS_READY" != "true" ]; then
    sudo journalctl -u jenkins -n 80 --no-pager
    echo "ERROR: Jenkins HTTP readiness failed."
    exit 1
fi

echo "[PASS] Jenkins HTTP endpoint responding"

echo "===== SonarQube Readiness ====="

SONAR_READY=false

for attempt in $(seq 1 90); do

    if curl -fsS --max-time 5 \
        http://127.0.0.1:9000/api/system/status | \
        python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin).get("status") == "UP" else 1)' \
        2>/dev/null; then

        SONAR_READY=true
        break

    fi

    echo "Waiting for SonarQube: $attempt/90"
    sleep 10

done

if [ "$SONAR_READY" != "true" ]; then
    sudo docker logs --tail 100 sonarqube
    echo "ERROR: SonarQube readiness failed."
    exit 1
fi

echo "[PASS] SonarQube system status UP"

echo "===== Listening Ports ====="

sudo ss -tulnp

echo "===== VERIFICATION COMPLETED ====="
