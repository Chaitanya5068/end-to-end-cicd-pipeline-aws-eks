#!/usr/bin/env python3
"""Read-only application availability and HPA evidence via the existing SSM context."""
import argparse
import importlib.util
import json
from pathlib import Path
import sys
import time

import boto3
from botocore.exceptions import BotoCoreError, ClientError

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("eks_context", ROOT / "scripts/eks-context.py")
context = importlib.util.module_from_spec(spec)
spec.loader.exec_module(context)

REMOTE = """set -eu
kubectl --request-timeout=15s get nodes -o json > /dev/null
python3 - <<'PY'
import json, subprocess
def get(*args):
    return json.loads(subprocess.check_output(["kubectl", "--request-timeout=15s", *args, "-o", "json"], text=True))
nodes = get("get", "nodes")["items"]
pods = get("-n", "devops", "get", "pods", "-l", "app=devops-java-app")["items"]
dep = get("-n", "devops", "get", "deployment", "devops-java-app")
hpa = get("-n", "devops", "get", "hpa", "devops-java-app-hpa")
pdb = get("-n", "devops", "get", "pdb", "devops-java-app-pdb")
ready_nodes = [n["metadata"]["name"] for n in nodes if not n["spec"].get("unschedulable") and any(c["type"]=="Ready" and c["status"]=="True" for c in n["status"]["conditions"])]
active = [p for p in pods if not p["metadata"].get("deletionTimestamp")]
ready = [p for p in active if any(c["type"]=="Ready" and c["status"]=="True" for c in p.get("status",{}).get("conditions",[]))]
print(json.dumps({"ready_nodes":ready_nodes,"ready_pod_nodes":[p["spec"].get("nodeName") for p in ready],
"active_pods":len(active),"desired":dep["spec"].get("replicas",1),"available":dep["status"].get("availableReplicas",0),
"generation":dep["metadata"]["generation"],"observed_generation":dep["status"].get("observedGeneration",0),
"updated":dep["status"].get("updatedReplicas",0),"image":dep["spec"]["template"]["spec"]["containers"][0]["image"],
"spread":dep["spec"]["template"]["spec"].get("topologySpreadConstraints",[]),
"hpa_min":hpa["spec"]["minReplicas"],"hpa_max":hpa["spec"]["maxReplicas"],
"hpa_metrics":hpa["spec"]["metrics"],"hpa_status":hpa["status"],
"pdb_min":pdb["spec"].get("minAvailable"),"pdb_healthy":pdb["status"].get("currentHealthy",0),
"pdb_disruptions":pdb["status"].get("disruptionsAllowed",0)}))
PY
"""


def evaluate(data):
    nodes = set(data["ready_nodes"])
    placements = data["ready_pod_nodes"]
    desired = data["desired"]
    spread = any(c.get("topologyKey") == "kubernetes.io/hostname" and
                 c.get("whenUnsatisfiable") == "DoNotSchedule" and c.get("maxSkew") == 1
                 for c in data["spread"])
    cpu = any(m.get("resource", {}).get("name") == "cpu" and
              m["resource"]["target"].get("averageUtilization") == 70 for m in data["hpa_metrics"])
    metrics_ready = any(c["type"] == "ScalingActive" and c["status"] == "True"
                        for c in data["hpa_status"].get("conditions", []))
    return {
        "Two schedulable Ready nodes": len(nodes) == 2,
        "Rollout converged": data["generation"] == data["observed_generation"] and
            data["available"] == data["updated"] == len(placements) == data["active_pods"] == desired and desired >= 2,
        "Ready replicas distributed across both nodes": len(nodes) == 2 and set(placements) == nodes and
            max((placements.count(n) for n in nodes), default=0) - min((placements.count(n) for n in nodes), default=0) <= 1,
        "Hard hostname spread": spread,
        "HPA 2-6 replicas / CPU 70%": data["hpa_min"] == 2 and data["hpa_max"] == 6 and cpu,
        "HPA metrics active": metrics_ready,
        "PDB protects one healthy replica": data["pdb_min"] == 1 and data["pdb_healthy"] >= 2,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--commit", help="Expected 12-character deployed commit prefix")
    args = parser.parse_args()
    try:
        if args.commit and (len(args.commit) != 12 or any(c not in "0123456789abcdef" for c in args.commit)):
            raise RuntimeError("Expected a 12-character lowercase commit prefix.")
        ctx = context.discover()
        session = boto3.Session(region_name=ctx[1])
        context.verify(session, ctx)
        ssm = session.client("ssm", config=context.SDK)
        command = context.remote_command(ctx[1], ctx[2], False).replace(
            "exec bash scripts/verify-eks-context.sh", "bash scripts/verify-eks-context.sh >/dev/null\n") + REMOTE
        cid = ssm.send_command(InstanceIds=[ctx[3]], DocumentName="AWS-RunShellScript",
            Comment="Read-only application HA inspection", TimeoutSeconds=60,
            Parameters={"commands":[command],"executionTimeout":["120"]})["Command"]["CommandId"]
        done = False
        try:
            deadline = time.monotonic()+210
            while time.monotonic()<deadline:
                try:
                    result = ssm.get_command_invocation(CommandId=cid, InstanceId=ctx[3])
                except ClientError as exc:
                    if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                        raise
                    time.sleep(3)
                    continue
                if result["Status"] in context.TERMINAL:
                    done = True
                    if result["Status"] != "Success" or result.get("ResponseCode") != 0:
                        raise RuntimeError("HA inspection failed; inspect SSM invocation.")
                    data = json.loads(result["StandardOutputContent"])
                    checks = evaluate(data)
                    if args.commit:
                        checks["Expected deployed commit"] = data["image"].split(":")[-1].startswith(args.commit+"-")
                    for label, passed in checks.items():
                        print(("[PASS] " if passed else "[FAIL] ") + label)
                    print("Ready pods:", len(data["ready_pod_nodes"]), "Desired:", data["desired"])
                    print("Pod placement:", data["ready_pod_nodes"])
                    print("HPA current metrics:", json.dumps(data["hpa_status"].get("currentMetrics", [])))
                    print("PDB disruptions allowed:", data["pdb_disruptions"])
                    return 0 if all(checks.values()) else 1
                time.sleep(3)
            raise RuntimeError("HA inspection timed out.")
        finally:
            if not done:
                try:
                    ssm.cancel_command(CommandId=cid, InstanceIds=[ctx[3]])
                except (ClientError, BotoCoreError):
                    print("[WARN] Cancellation unconfirmed; command has bounded timeout.")
    except KeyboardInterrupt:
        return 130
    except (RuntimeError, BotoCoreError, ClientError, ValueError, KeyError, OSError) as exc:
        print("[ERROR] " + type(exc).__name__, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
