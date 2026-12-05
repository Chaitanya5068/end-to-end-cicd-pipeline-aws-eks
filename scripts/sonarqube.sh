#!/bin/bash
set -euo pipefail

echo "===== Installing SonarQube ====="

# SonarQube Community 26.12.0.136340, Linux AMD64.
SONAR_IMAGE="sonarqube@sha256:3716d75ab09e213b7147a5cf672e6a47e754aa9d10bcd4f30c6a6af24c1687ac"

sudo tee /etc/sysctl.d/99-sonarqube.conf > /dev/null <<EOF
vm.max_map_count=524288
fs.file-max=131072
EOF

sudo sysctl --system

sudo docker volume create sonarqube_data
sudo docker volume create sonarqube_logs
sudo docker volume create sonarqube_extensions

if sudo docker container inspect sonarqube >/dev/null 2>&1; then

    EXISTING_IMAGE=$(sudo docker inspect \
        --format '{{.Config.Image}}' sonarqube)

    if [ "$EXISTING_IMAGE" != "$SONAR_IMAGE" ]; then
        echo "ERROR: Existing SonarQube uses a different image."
        echo "Review the existing container before upgrading."
        exit 1
    fi

    sudo docker update --memory 4g --memory-swap 4g sonarqube
    sudo docker start sonarqube

else

    sudo docker pull "$SONAR_IMAGE"

    sudo docker run -d \
        --name sonarqube \
        --memory 4g --memory-swap 4g \
        --restart unless-stopped \
        --add-host=host.docker.internal:host-gateway \
        -p 127.0.0.1:9000:9000 \
        --ulimit nofile=131072:131072 \
        --ulimit nproc=8192:8192 \
        -v sonarqube_data:/opt/sonarqube/data \
        -v sonarqube_logs:/opt/sonarqube/logs \
        -v sonarqube_extensions:/opt/sonarqube/extensions \
        "$SONAR_IMAGE"

fi

sudo docker ps --filter name=sonarqube

echo "===== SonarQube Container Started ====="
