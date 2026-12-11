import json
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
jenkins = (root / "terraform/modules/jenkins/main.tf").read_text()
platform = (root / "platform.tf").read_text(encoding="utf-8")
start, end = "# BEGIN SOURCE: eks-bootstrap.tf\n", "# END SOURCE: eks-bootstrap.tf\n"
if platform.count(start) != 1 or platform.count(end) != 1:
    raise SystemExit("Missing or duplicate EKS bootstrap section")
eks = platform.split(start, 1)[1].split(end, 1)[0]
scripts = re.findall(r'"([^"]+\.(?:sh|py))"', jenkins.split("installation_scripts")[0])
files = {}
for name in scripts:
    files[name] = (root / "scripts" / name).read_bytes()
import base64
encode = lambda data: base64.b64encode(data).decode()
config = dict(enable_disaster_recovery=True, aws_region="us-east-1", eks_cluster_name="devops-abcdef123456-eks", ecr_repository_name="devops-abcdef123456-java-app", application_namespace="devops", logs_bucket_name="devops-abcdef123456-000000000000-logs", ec2_log_group="/devops-abcdef123456/ec2", repository_branch="main", notification_topic_arn="arn:aws:sns:us-east-1:"+"0"*12+":devops-abcdef123456-pipeline")
jvars = dict(scripts={k: encode(v.replace(b"\r\n", b"\n")) for k,v in files.items()}, deployment_config=encode(json.dumps(config, separators=(",", ":")).encode()))
paths = set()
for pattern in re.findall(r'fileset\(path.module, "([^"]+)"\)', eks):
    paths.update(str(p.relative_to(root)) for p in root.glob(pattern) if p.is_file())
paths.update(p for p in re.findall(r'"((?:scripts|kubernetes)/[^"]+\.(?:sh|py|yaml))"', eks) if "*" not in p)
evars = dict(autoscaler_role="arn:aws:iam::"+"0"*12+":role/devops-abcdef123456-cluster-autoscaler", region="us-east-1", cluster=config["eks_cluster_name"], vpc="vpc-0123456789abcdef0", alb_role="arn:aws:iam::"+"0"*12+":role/devops-abcdef123456-alb", bucket=config["logs_bucket_name"], assets={p: {"key": "bootstrap/"+__import__("hashlib").sha256((root/p).read_bytes()).hexdigest()+"/"+p, "sha256": __import__("hashlib").sha256((root/p).read_bytes()).hexdigest()} for p in sorted(paths)})
import tempfile
import gzip
failed = False
with tempfile.TemporaryDirectory() as directory:
    for name, template, variables in [("Jenkins", "terraform/modules/jenkins/user-data.sh.tftpl", jvars), ("EKS bootstrap", "terraform/bootstrap-eks.sh.tftpl", evars)]:
        fixture = Path(directory)
        (fixture / "fixture.json").write_text(json.dumps(variables))
        (fixture / "main.tf.json").write_text(json.dumps({
            "output": {"payload": {"value": "${base64gzip(templatefile(" + json.dumps(str(root/template)) + ", jsondecode(file(\"fixture.json\"))))}"}}
        }))
        result = subprocess.run(["terraform", "console", "-no-color"], cwd=directory, input='base64gzip(templatefile(' + json.dumps(str(root/template)) + ', jsondecode(file("fixture.json"))))\n', text=True, capture_output=True, timeout=60)
        if result.returncode:
            raise SystemExit(result.stderr)
        compressed = base64.b64decode(json.loads(result.stdout.strip()))
        print(f"{name}: {len(compressed)} / 16384 bytes", flush=True)
        subprocess.run(["bash", "-n"], input=gzip.decompress(compressed), check=True, timeout=15)
        failed |= len(compressed) > 16384
if failed:
    raise SystemExit("Bootstrap payload exceeds EC2 limit")
