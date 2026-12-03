#!/bin/bash
set -euo pipefail

echo "===== Installing Java 21 ====="

sudo apt-get update
sudo apt-get install -y openjdk-21-jdk

java -version

echo "===== Java Installation Completed ====="
