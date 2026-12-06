#!/bin/bash
set -euo pipefail

echo "===== Installing Jenkins ====="

sudo apt-get update
sudo apt-get install -y curl fontconfig openjdk-21-jre

sudo install -m 0755 -d /etc/apt/keyrings

sudo curl -fsSL \
    https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key \
    -o /etc/apt/keyrings/jenkins-keyring.asc

echo "deb [signed-by=/etc/apt/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" | \
    sudo tee /etc/apt/sources.list.d/jenkins.list > /dev/null

sudo apt-get update
sudo apt-get install -y jenkins

sudo usermod -aG docker jenkins

sudo install -d -m 0755 /etc/systemd/system/jenkins.service.d
sudo tee /etc/systemd/system/jenkins.service.d/memory.conf >/dev/null <<'EOF'
[Service]
Environment="JAVA_OPTS=-Djava.awt.headless=true -Xms256m -Xmx1024m"
EOF

sudo systemctl daemon-reload
sudo systemctl enable jenkins
sudo systemctl restart jenkins

sudo systemctl is-active jenkins

echo "===== Jenkins Installation Completed ====="
