#!/bin/bash
set -euo pipefail
bucket=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json")).get("logs_bucket_name",""))')
[[ -n "$bucket" ]] || exit 0
[[ "${BUILD_NUMBER:-}" =~ ^[0-9]+$ && "${GIT_SHA:-}" =~ ^[a-f0-9]{12}$ ]] || exit 0
prefix="s3://$bucket/cicd/$(date -u +%Y/%m/%d)/$GIT_SHA-$BUILD_NUMBER"
for dir in application/target/surefire-reports application/target/site/jacoco; do
    if [[ -d "$dir" ]]; then
        aws s3 cp "$dir/" "$prefix/$dir/" --recursive --only-show-errors --no-follow-symlinks
    fi
done
if [[ -f trivy-report.txt && ! -L trivy-report.txt ]]; then
    aws s3 cp trivy-report.txt "$prefix/trivy-report.txt" --only-show-errors
fi
