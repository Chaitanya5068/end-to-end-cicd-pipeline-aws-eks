#!/bin/bash
set -euo pipefail

echo "===== Installing Git ====="

sudo apt-get update
sudo apt-get install -y git

git --version

echo "===== Git Installation Completed ====="
