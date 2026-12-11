#!/bin/bash
set -euo pipefail

echo "===== DEVOPS TOOLS VERIFICATION ====="

java -version
mvn -version
git --version
docker --version
python3 -c 'import boto3; print(boto3.__version__)'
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

region=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json"))["aws_region"])')
sudo -u jenkins -H python3 -c 'import boto3,sys; print(boto3.client("sts", region_name=sys.argv[1]).get_caller_identity()["Arn"])' "$region"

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

echo "===== RECORD DEPENDENCY INVENTORY ====="
# Record only package/plugin names and versions, never environment or credentials.
umask 077
inventory=/etc/devops/dependencies
install -d -m 0700 "$inventory"
dpkg-query -W -f='${Package}=${Version}\n' | LC_ALL=C sort > "$inventory/packages.txt"
python3 - "$inventory" <<'PY'
from pathlib import Path
import sys, zipfile, hashlib
out = Path(sys.argv[1])
plugins = {}
for path in sorted(Path("/var/lib/jenkins/plugins").glob("*")):
    if path.suffix not in {".jpi", ".hpi"}:
        continue
    with zipfile.ZipFile(path) as archive:
        raw = archive.read("META-INF/MANIFEST.MF").decode("utf-8")
    lines = raw.replace("\r\n", "\n").replace("\n ", "").splitlines()
    headers = dict(line.split(": ", 1) for line in lines if ": " in line)
    name, version = headers["Short-Name"], headers["Plugin-Version"]
    if not name or not version or name in plugins:
        raise SystemExit("Invalid or duplicate installed plugin metadata")
    plugins[name] = (version, hashlib.sha256(path.read_bytes()).hexdigest())
if not plugins:
    raise SystemExit("No installed Jenkins plugins found")
(out / "jenkins-plugins.txt").write_text("".join(f"{name}:{version}\n" for name, (version, digest) in sorted(plugins.items())))
(out / "jenkins-plugin-sha256.txt").write_text("".join(f"{digest}  {name}:{version}\n" for name, (version, digest) in sorted(plugins.items())))
PY
bucket=$(python3 -c 'import json; print(json.load(open("/etc/devops/deployment.json")).get("logs_bucket_name",""))')
if [[ -n "$bucket" ]]; then
    prefix="infrastructure/ec2/dependencies/$(date -u +%Y%m%dT%H%M%SZ)"
    for name in packages.txt jenkins-plugins.txt jenkins-plugin-sha256.txt; do
        python3 -c 'import boto3,sys; boto3.client("s3", region_name=sys.argv[1]).upload_file(sys.argv[2],sys.argv[3],sys.argv[4])' "$region" "$inventory/$name" "$bucket" "$prefix/$name"
    done
fi
echo "Dependency inventory recorded."
echo "===== VERIFICATION COMPLETED ====="
