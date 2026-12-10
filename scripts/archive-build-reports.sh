#!/bin/bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
read -r bucket region < <(python3 -c 'import json; c=json.load(open("/etc/devops/deployment.json")); print(c["logs_bucket_name"], c["aws_region"])')
[[ -n "$bucket" ]] || exit 0
[[ "${BUILD_NUMBER:-}" =~ ^[0-9]+$ && "${GIT_SHA:-}" =~ ^[a-f0-9]{12}$ ]] || exit 0
prefix="cicd/$(date -u +%Y/%m/%d)/$GIT_SHA-$BUILD_NUMBER"
dir=application/target/surefire-reports
if [[ -d "$dir" && ! -L application && ! -L application/target && ! -L "$dir" ]]; then
    while IFS= read -r -d '' path; do
        python3 "$script_dir/aws-sdk.py" --region "$region" upload "$path" "$bucket" "$prefix/$path"
    done < <(find "$dir" -type f -print0)
fi
if [[ -f trivy-report.txt && ! -L trivy-report.txt ]]; then
    python3 "$script_dir/aws-sdk.py" --region "$region" upload trivy-report.txt "$bucket" "$prefix/trivy-report.txt"
fi
