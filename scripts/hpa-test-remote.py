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


GENERATOR = "import http.client\nimport json\nimport os\nimport threading\nimport time\n\nduration = int(os.environ[\"DURATION\"])\nworkers = int(os.environ[\"WORKERS\"])\nceiling = int(os.environ[\"QPS\"])\nhost = \"devops-java-app.devops.svc.cluster.local\"\nstart = time.monotonic()\nend = start + duration\nstop = threading.Event()\nlock = threading.Lock()\nstats = {\"ok\": 0, \"bad\": 0, \"latency_ms\": 0.0}\nnext_slot = start\n\n\ndef request(conn, path):\n    conn.request(\"GET\", path)\n    response = conn.getresponse()\n    response.read()\n    return response.status == 200\n\n\ndef worker():\n    global next_slot\n    conn = http.client.HTTPConnection(host, 80, timeout=3)\n    try:\n        while not stop.is_set():\n            with lock:\n                now = time.monotonic()\n                stage = min(3, int((now-start)*4/duration)+1)\n                rate = max(1, ceiling*stage//3)\n                slot = max(now, next_slot)\n                next_slot = slot + 1/rate\n            if slot >= end or stop.wait(max(0, slot-time.monotonic())):\n                break\n            before = time.monotonic()\n            try:\n                ok = request(conn, \"/api/info\")\n            except (OSError, http.client.HTTPException):\n                ok = False\n                conn.close()\n            with lock:\n                stats[\"ok\" if ok else \"bad\"] += 1\n                stats[\"latency_ms\"] += (time.monotonic()-before)*1000\n    finally:\n        conn.close()\n\n\nthreads = [threading.Thread(target=worker) for _ in range(workers)]\nfor thread in threads:\n    thread.start()\ngood = bad = 0\nhealth = http.client.HTTPConnection(host, 80, timeout=3)\ntry:\n    while time.monotonic() < end:\n        try:\n            ok = request(health, \"/api/health\")\n        except (OSError, http.client.HTTPException):\n            ok = False\n            health.close()\n        good += int(ok)\n        bad += int(not ok)\n        print(f\"HEALTH {good} {bad}\", flush=True)\n        with lock:\n            total = stats[\"ok\"] + stats[\"bad\"]\n            print(\"TRAFFIC \" + json.dumps({\"requests\": total, \"errors\": stats[\"bad\"],\n                  \"avg_ms\": round(stats[\"latency_ms\"]/max(1,total),2),\n                  \"elapsed\": round(time.monotonic()-start,1)}), flush=True)\n            excessive = total >= 100 and stats[\"bad\"]/total > 0.01\n        if bad or excessive:\n            stop.set()\n            raise SystemExit(\"Health or request error guard triggered\")\n        stop.wait(min(5, max(0,end-time.monotonic())))\nfinally:\n    stop.set()\n    health.close()\n    for thread in threads:\n        thread.join()\nwith lock:\n    total = stats[\"ok\"] + stats[\"bad\"]\n    print(\"TRAFFIC \" + json.dumps({\"requests\":total,\"errors\":stats[\"bad\"],\n          \"avg_ms\":round(stats[\"latency_ms\"]/max(1,total),2),\n          \"elapsed\":round(time.monotonic()-start,1)}), flush=True)\nprint(f\"HEALTH {good} {bad}\", flush=True)\nprint(\"LOAD_COMPLETE\", flush=True)\n"


def job_manifest(name, duration, workers, qps=900):
    return {"apiVersion": "batch/v1", "kind": "Job",
            "metadata": {"name": name, "namespace": NS, "labels": {"purpose": OWNER}},
            "spec": {"backoffLimit": 0, "activeDeadlineSeconds": duration + 120,
                     "ttlSecondsAfterFinished": 120,
                     "template": {"metadata": {"labels": {"purpose": OWNER}},
                                  "spec": {"restartPolicy": "Never", "automountServiceAccountToken": False,
                                           "terminationGracePeriodSeconds": 5,
                                           "securityContext": {"runAsNonRoot": True, "runAsUser": 65534,
                                                               "seccompProfile": {"type": "RuntimeDefault"}},
                                           "containers": [{"name": "load", "image": "python:3.12-slim",
                                                           "command": ["python", "-B", "-c", GENERATOR],
                                                           "env": [{"name": "DURATION", "value": str(duration)},
                                                                   {"name": "WORKERS", "value": str(workers)},
                                                                   {"name": "QPS", "value": str(qps)}],
                                                           "resources": {"requests": {"cpu": "200m", "memory": "32Mi"},
                                                                         "limits": {"cpu": "1000m", "memory": "128Mi"}},
                                                           "securityContext": {"allowPrivilegeEscalation": False,
                                                                               "readOnlyRootFilesystem": True,
                                                                               "capabilities": {"drop": ["ALL"]}}}]}}}}


def health(name):
    try:
        logs = kube("logs", "job/" + name, "--tail=8")
    except subprocess.CalledProcessError:
        return None, False, None
    samples = [line.split() for line in logs.splitlines() if line.startswith("HEALTH ")]
    traffic = [json.loads(line[8:]) for line in logs.splitlines() if line.startswith("TRAFFIC ")]
    return (tuple(map(int, samples[-1][1:])) if samples else None,
            "LOAD_COMPLETE" in logs.splitlines(), traffic[-1] if traffic else None)


def emit(phase, s, probe=None):
    print(json.dumps({"phase": phase, "cpu": s["cpu"], "desired": s["desired"],
                      "hpa_desired": s["hpa_desired"], "ready": s["ready"],
                      "placement": s["placement"], "health": probe}), flush=True)


def run(name, duration, workers, commit, qps=900):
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
        kube("create", "-f", "-", payload=job_manifest(name, duration, workers, qps))
        created = True
        deadline = time.monotonic() + duration + 120
        while time.monotonic() < deadline:
            s = snapshot()
            probe, complete, traffic = health(name)
            emit("load", s, probe)
            if traffic:
                try:
                    usage = kube("top", "pod", "-l", "job-name=" + name, "--no-headers").split()
                    traffic["generator_cpu"] = usage[1] if len(usage) >= 3 else None
                except subprocess.SubprocessError:
                    traffic["generator_cpu"] = None
                print(json.dumps({"phase": "traffic", **traffic}), flush=True)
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
                if not complete or not probe or probe[0] == 0 or not traffic or traffic["requests"] == 0:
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
              "health_failures": probe[1], "traffic": traffic,
              "passed": scaled_balanced and down and cleanup and probe[1] == 0 and traffic["errors"]/traffic["requests"] <= 0.01}
    print(json.dumps(result), flush=True)
    return 0 if result["passed"] else 2


if __name__ == "__main__":
    try:
        sys.exit(run(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], int(sys.argv[5])))
    except (RuntimeError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        print(json.dumps({"phase": "error", "reason": str(exc) if isinstance(exc, RuntimeError) else type(exc).__name__}), flush=True)
        sys.exit(1)
