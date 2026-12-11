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
python3 - <<'PY'
import json, subprocess
from decimal import Decimal
def get(*args):
    return json.loads(subprocess.check_output(["kubectl", "--request-timeout=15s", *args, "-o", "json"], text=True))
nodes = get("get", "nodes")["items"]
pods = get("-n", "devops", "get", "pods", "-l", "app=devops-java-app")["items"]
dep = get("-n", "devops", "get", "deployment", "devops-java-app")
hpa = get("-n", "devops", "get", "hpa", "devops-java-app-hpa")
pdb = get("-n", "devops", "get", "pdb", "devops-java-app-pdb")
ready_nodes = [n["metadata"]["name"] for n in nodes if not n["spec"].get("unschedulable") and any(c["type"]=="Ready" and c["status"]=="True" for c in n["status"]["conditions"])]
active = [p for p in pods if not p["metadata"].get("deletionTimestamp")]
# Compact, non-secret diagnostics; never emit full Pod specs or environment.
def quantity(v):
    v = str(v)
    suffixes = {"n": Decimal("0.000000001"), "u": Decimal("0.000001"), "m": Decimal("0.001"),
                "Ki": Decimal(1024), "Mi": Decimal(1024)**2, "Gi": Decimal(1024)**3,
                "Ti": Decimal(1024)**4, "Pi": Decimal(1024)**5, "Ei": Decimal(1024)**6,
                "k": Decimal(1000), "M": Decimal(1000)**2, "G": Decimal(1000)**3,
                "T": Decimal(1000)**4, "P": Decimal(1000)**5, "E": Decimal(1000)**6}
    for suffix in sorted(suffixes, key=len, reverse=True):
        if v.endswith(suffix):
            return Decimal(v[:-len(suffix)]) * suffixes[suffix]
    return Decimal(v)
def requests(p, resource):
    spec = p["spec"]
    # Regular and restartable init containers, including their overlap.
    running = sum((quantity(c.get("resources",{}).get("requests",{}).get(resource,"0"))
                   for c in spec.get("containers",[])), Decimal(0))
    sidecars = Decimal(0)
    peak = Decimal(0)
    for c in spec.get("initContainers",[]):
        req = quantity(c.get("resources",{}).get("requests",{}).get(resource,"0"))
        if c.get("restartPolicy") == "Always":
            sidecars += req
            peak = max(peak, sidecars)
        else:
            peak = max(peak, sidecars + req)
    base = max(running + sidecars, peak)
    pod_req = spec.get("resources",{}).get("requests",{}).get(resource)
    if pod_req is not None:
        base = quantity(pod_req)
    return base + quantity(spec.get("overhead",{}).get(resource,"0"))
all_pods = get("get", "pods", "-A")["items"]
diagnostics = []
for n in nodes:
    name = n["metadata"]["name"]
    assigned = [p for p in all_pods if p["spec"].get("nodeName")==name
                and p.get("status",{}).get("phase") not in ("Succeeded","Failed")]
    alloc = n["status"]["allocatable"]
    labels = n["metadata"].get("labels",{})
    diagnostics.append({"node":name,"hostname":labels.get("kubernetes.io/hostname"),
        "zone":labels.get("topology.kubernetes.io/zone"),
        "taints":n["spec"].get("taints",[]),"cordoned":n["spec"].get("unschedulable",False),
        "pressure":[c["type"] for c in n["status"]["conditions"] if c["type"].endswith("Pressure") and c["status"]=="True"],
        "cpu_alloc_m":int(quantity(alloc["cpu"])*1000),
        "cpu_requested_m":int(sum((requests(p,"cpu") for p in assigned),Decimal(0))*1000),
        "memory_alloc_mib":int(quantity(alloc["memory"])/1048576),
        "memory_requested_mib":int(sum((requests(p,"memory") for p in assigned),Decimal(0))/1048576),
        "pod_slots":[len(assigned),int(alloc["pods"])]})
pod_diagnostics = [{"node":p["spec"].get("nodeName"),
    "revision":p["metadata"].get("labels",{}).get("pod-template-hash"),
    "phase":p.get("status",{}).get("phase"),
    "scheduling":[{"reason":c.get("reason"),"message":c.get("message","")[:300]}
        for c in p.get("status",{}).get("conditions",[]) if c["type"]=="PodScheduled" and c["status"]!="True"],
    "spread": [{"key":c.get("topologyKey"),"matchLabelKeys":c.get("matchLabelKeys",[]),
        "selector":c.get("labelSelector",{})} for c in p["spec"].get("topologySpreadConstraints",[])]}
    for p in active]
ready = [p for p in active if any(c["type"]=="Ready" and c["status"]=="True" for c in p.get("status",{}).get("conditions",[]))]
print(json.dumps({"ready_nodes":ready_nodes,"ready_pod_nodes":[p["spec"].get("nodeName") for p in ready],
"node_diagnostics":diagnostics,"pod_diagnostics":pod_diagnostics,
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
    revision_aware = any(c.get("topologyKey") == "kubernetes.io/hostname" and
                         "pod-template-hash" in c.get("matchLabelKeys", []) for c in data["spread"])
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
        "Revision-aware hostname spread": revision_aware,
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
                    print("Node capacity and scheduling diagnostics:")
                    for node in data["node_diagnostics"]:
                        print(json.dumps(node, sort_keys=True))
                    print("Application revision and scheduling diagnostics:")
                    for pod in data["pod_diagnostics"]:
                        print(json.dumps(pod, sort_keys=True))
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
    except ClientError as exc:
        print("[ERROR] " + exc.operation_name + ": " + exc.response["Error"]["Code"], file=sys.stderr)
        return 1
    except RuntimeError as exc:
        print("[ERROR] " + str(exc), file=sys.stderr)
        return 1
    except (BotoCoreError, ValueError, KeyError, OSError) as exc:
        print("[ERROR] " + type(exc).__name__, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
