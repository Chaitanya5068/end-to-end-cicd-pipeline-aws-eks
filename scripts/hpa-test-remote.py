"""Runs on the verified bootstrap instance; creates only a bounded test Job."""
import json
import subprocess
import sys
import time
from collections import Counter

NS = "devops"
APP = "devops-java-app"
LABEL = "app=" + APP
SERVICE = "http://devops-java-app.devops.svc.cluster.local"
OWNER = "devops-hpa-test"


def kube(*args, payload=None):
    return subprocess.run(["kubectl", "--request-timeout=15s", "-n", NS, *args],
                          input=json.dumps(payload) if payload is not None else None,
                          text=True, capture_output=True, timeout=25, check=True).stdout


def get(*args):
    return json.loads(kube("get", *args, "-o", "json"))


def ready(p):
    return not p["metadata"].get("deletionTimestamp") and any(
        c["type"] == "Ready" and c["status"] == "True"
        for c in p.get("status", {}).get("conditions", []))


def snapshot():
    dep = get("deployment", APP)
    hpa = get("hpa", APP + "-hpa")
    pods = get("pods", "-l", LABEL)["items"]
    nodes = get("nodes")["items"]
    eligible = sorted(n["metadata"]["name"] for n in nodes
                      if not n["spec"].get("unschedulable") and ready(n))
    # Nodes have the same Ready condition shape as pods.
    placements = Counter(p["spec"]["nodeName"] for p in pods if ready(p))
    status = hpa["status"]
    cpu = next((m["resource"]["current"].get("averageUtilization")
                for m in status.get("currentMetrics", [])
                if m.get("resource", {}).get("name") == "cpu"), None)
    return {"image": dep["spec"]["template"]["spec"]["containers"][0]["image"],
            "generation": dep["metadata"]["generation"],
            "observed": dep["status"].get("observedGeneration", 0),
            "desired": dep["spec"].get("replicas", 1),
            "updated": dep["status"].get("updatedReplicas", 0),
            "available": dep["status"].get("availableReplicas", 0),
            "ready": sum(placements.values()), "placement": dict(placements),
            "nodes": eligible, "cpu": cpu,
            "hpa_desired": status.get("desiredReplicas", 0),
            "hpa_active": any(c["type"] == "ScalingActive" and c["status"] == "True"
                              for c in status.get("conditions", [])),
            "min": hpa["spec"]["minReplicas"], "max": hpa["spec"]["maxReplicas"],
            "target": next((m["resource"]["target"].get("averageUtilization")
                            for m in hpa["spec"]["metrics"]
                            if m.get("resource", {}).get("name") == "cpu"), None)}


def balanced(s):
    return (len(s["nodes"]) == 2 and set(s["placement"]) == set(s["nodes"])
            and max(s["placement"].values()) - min(s["placement"].values()) <= 1)


def converged(s):
    return s["generation"] == s["observed"] and s["desired"] == s["updated"] == s["available"] == s["ready"]


def job_manifest(name, duration, workers):
    # Separate health probe logs cumulative request successes/errors every 5 seconds.
    # Load workers are paced and bounded; the Job deadline also covers image pulls.
    script = """set -eu
end=$(( $(date +%s) + DURATION ))
for i in $(seq 1 "$WORKERS"); do
  (
    while [ "$(date +%s)" -lt "$end" ]; do
      wget -q -T 3 -O /dev/null "$SERVICE/api/info" || true
      sleep 0.05
    done
  ) &
done
ok=0
bad=0
while [ "$(date +%s)" -lt "$end" ]; do
  if wget -q -T 3 -O /dev/null "$SERVICE/api/health"; then
    ok=$((ok+1))
  else
    bad=$((bad+1))
  fi
  echo "HEALTH $ok $bad"
  sleep 5
done
wait
echo "HEALTH $ok $bad"
echo LOAD_COMPLETE
"""
    return {"apiVersion": "batch/v1", "kind": "Job",
            "metadata": {"name": name, "namespace": NS, "labels": {"purpose": OWNER}},
            "spec": {"backoffLimit": 0, "activeDeadlineSeconds": duration + 120,
                     "ttlSecondsAfterFinished": 120,
                     "template": {"metadata": {"labels": {"purpose": OWNER}},
                                  "spec": {"restartPolicy": "Never", "automountServiceAccountToken": False,
                                           "terminationGracePeriodSeconds": 5,
                                           "securityContext": {"runAsNonRoot": True, "runAsUser": 65534,
                                                               "seccompProfile": {"type": "RuntimeDefault"}},
                                           "containers": [{"name": "load", "image": "busybox:1.37",
                                                           "command": ["sh", "-c", script],
                                                           "env": [{"name": "DURATION", "value": str(duration)},
                                                                   {"name": "WORKERS", "value": str(workers)},
                                                                   {"name": "SERVICE", "value": SERVICE}],
                                                           "resources": {"requests": {"cpu": "100m", "memory": "32Mi"},
                                                                         "limits": {"cpu": "500m", "memory": "128Mi"}},
                                                           "securityContext": {"allowPrivilegeEscalation": False,
                                                                               "readOnlyRootFilesystem": True,
                                                                               "capabilities": {"drop": ["ALL"]}}}]}}}}


def health(name):
    try:
        logs = kube("logs", "job/" + name, "--tail=8")
    except subprocess.CalledProcessError:
        return None, False
    samples = [line.split() for line in logs.splitlines() if line.startswith("HEALTH ")]
    return tuple(map(int, samples[-1][1:])) if samples else None, "LOAD_COMPLETE" in logs.splitlines()


def emit(phase, s, probe=None):
    print(json.dumps({"phase": phase, "cpu": s["cpu"], "desired": s["desired"],
                      "hpa_desired": s["hpa_desired"], "ready": s["ready"],
                      "placement": s["placement"], "health": probe}), flush=True)


def run(name, duration, workers, commit):
    baseline = snapshot()
    if (not converged(baseline) or not balanced(baseline) or baseline["ready"] != 2
            or baseline["min"] != 2 or baseline["max"] != 6 or baseline["target"] != 70
            or not baseline["hpa_active"] or baseline["cpu"] is None
            or not baseline["image"].split(":")[-1].startswith(commit + "-")):
        raise RuntimeError("Baseline not healthy or expected revision not deployed")
    if get("jobs", "-l", "purpose=" + OWNER)["items"]:
        raise RuntimeError("Existing HPA test Job; inspect before retrying")
    emit("baseline", baseline)
    created = False
    peak = 2
    scaled_balanced = False
    probe = None
    complete = False
    cleanup = False
    try:
        kube("create", "-f", "-", payload=job_manifest(name, duration, workers))
        created = True
        deadline = time.monotonic() + duration + 120
        while time.monotonic() < deadline:
            s = snapshot()
            probe, complete = health(name)
            emit("load", s, probe)
            if s["image"] != baseline["image"] or s["nodes"] != baseline["nodes"]:
                raise RuntimeError("Deployment or worker membership changed during test")
            if s["ready"] < 2 or (probe and probe[1]):
                raise RuntimeError("Availability or sampled service health degraded")
            peak = max(peak, s["ready"])
            scaled_balanced |= s["ready"] > 2 and converged(s) and balanced(s)
            job = get("job", name)
            if job["status"].get("failed"):
                raise RuntimeError("Load Job failed")
            if job["status"].get("succeeded"):
                if not complete or not probe or probe[0] == 0:
                    raise RuntimeError("Load completion or health evidence missing")
                break
            time.sleep(15)
        else:
            raise RuntimeError("Load Job timed out")
    finally:
        if created:
            kube("delete", "job", name, "--cascade=foreground", "--ignore-not-found", "--wait=true", "--timeout=45s")
            cleanup = not get("pods", "-l", "job-name=" + name)["items"]
            print(json.dumps({"phase": "cleanup", "verified": cleanup}), flush=True)
    if not cleanup:
        raise RuntimeError("Load generator cleanup not verified")
    down = False
    # 300s stabilization + up to four 60s removals + reconciliation margin.
    deadline = time.monotonic() + 660
    while time.monotonic() < deadline:
        s = snapshot()
        emit("cooldown", s)
        if s["image"] != baseline["image"] or s["nodes"] != baseline["nodes"] or s["ready"] < 2:
            raise RuntimeError("Availability or deployment changed during cooldown")
        if converged(s) and balanced(s) and s["ready"] == 2:
            down = peak > 2
            break
        time.sleep(15)
    result = {"phase": "result", "peak_ready": peak, "balanced_scale_up": scaled_balanced,
              "scale_down": down, "cleanup": cleanup, "health_samples": probe[0],
              "health_failures": probe[1], "passed": scaled_balanced and down and cleanup and probe[1] == 0}
    print(json.dumps(result), flush=True)
    return 0 if result["passed"] else 2


if __name__ == "__main__":
    try:
        sys.exit(run(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]))
    except (RuntimeError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        print(json.dumps({"phase": "error", "reason": str(exc) if isinstance(exc, RuntimeError) else type(exc).__name__}), flush=True)
        sys.exit(1)
