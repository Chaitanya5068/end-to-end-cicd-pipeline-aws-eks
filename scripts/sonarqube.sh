#!/bin/bash
set -euo pipefail

echo "===== Installing SonarQube ====="

# Configure Linux kernel requirements
sudo tee /etc/sysctl.d/99-sonarqube.conf > /dev/null <<EOF
vm.max_map_count=524288
fs.file-max=131072
EOF

sudo sysctl --system

# Create persistent Docker volumes
sudo docker volume create sonarqube_data
sudo docker volume create sonarqube_logs
sudo docker volume create sonarqube_extensions

# Start SonarQube if not already running
if sudo docker container inspect sonarqube >/dev/null 2>&1; then
    sudo docker start sonarqube
else
    sudo docker run -d \
        --name sonarqube \
        --restart unless-stopped \
        --add-host=host.docker.internal:host-gateway \
        -p 127.0.0.1:9000:9000 \
        --ulimit nofile=131072:131072 \
        --ulimit nproc=8192:8192 \
        -v sonarqube_data:/opt/sonarqube/data \
        -v sonarqube_logs:/opt/sonarqube/logs \
        -v sonarqube_extensions:/opt/sonarqube/extensions \
        sonarqube:community
fi

sudo docker ps --filter name=sonarqube

echo "===== SonarQube Container Started ====="
