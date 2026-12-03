#!/bin/bash
set -euo pipefail

echo "===== Installing Maven ====="

sudo apt-get update
sudo apt-get install -y maven

mvn -version

echo "===== Maven Installation Completed ====="
