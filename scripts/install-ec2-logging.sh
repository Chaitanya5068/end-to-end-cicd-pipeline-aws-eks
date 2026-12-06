#!/bin/bash
set -euo pipefail
config=/etc/devops/deployment.json
bucket=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json"))["logs_bucket_name"])')
group=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json"))["ec2_log_group"])')
region=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json"))["aws_region"])')
[[ -n "$bucket" && -n "$group" ]] || exit 0
curl --fail --silent --show-error --location --retry 3 https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb -o /tmp/devops-cloudwatch-agent.deb
dpkg -i /tmp/devops-cloudwatch-agent.deb
rm -f /tmp/devops-cloudwatch-agent.deb
python3 - "$group" "$region" <<'PY'
import json, sys
group, region = sys.argv[1:]
paths = ["/var/log/devops-bootstrap.log", "/var/log/cloud-init-output.log", "/var/log/syslog", "/var/lib/jenkins/jobs/devops-platform/builds/*/log"]
config = {"agent": {"region": region}, "logs": {"logs_collected": {"files": {"collect_list": [
    {"file_path": p, "log_group_name": group, "log_stream_name": "{instance_id}/" + p.rsplit("/", 1)[-1]} for p in paths
]}}}}
with open("/opt/aws/amazon-cloudwatch-agent/etc/devops.json", "w") as f:
    json.dump(config, f)
PY
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -s -c file:/opt/aws/amazon-cloudwatch-agent/etc/devops.json
