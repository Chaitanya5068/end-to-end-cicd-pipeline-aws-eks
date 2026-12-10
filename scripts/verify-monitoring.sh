#!/usr/bin/env bash

set -euo pipefail

# Validate cluster identity before any live Kubernetes operation.
MONITORING_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$MONITORING_SCRIPT_DIR/verify-eks-context.sh"


PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

source "$PROJECT_DIR/monitoring/helm/versions.env"

PROM_PORT="${PROM_PORT:-19090}"
GRAFANA_PORT="${GRAFANA_PORT:-13000}"
ALERT_PORT="${ALERT_PORT:-19093}"

WORK_DIR="$(mktemp -d)"
PIDS=()

cleanup() {
    local status=$?
    if (( status != 0 )); then
        echo "Monitoring verification failed (exit $status)" >&2
        kubectl --request-timeout=15s -n "$MONITORING_NAMESPACE" get pods,deployments,statefulsets,daemonsets -o wide >&2 || true
        kubectl --request-timeout=15s -n "$MONITORING_NAMESPACE" get events --sort-by=.lastTimestamp >&2 || true
    fi
    for pid in "${PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done

    rm -rf "$WORK_DIR"
}

trap cleanup EXIT

for tool in kubectl helm curl python3; do
    command -v "$tool" >/dev/null || {
        echo "Missing required tool: $tool"
        exit 1
    }
done

echo "===== HELM RELEASE ====="

helm status "$MONITORING_RELEASE" \
    -n "$MONITORING_NAMESPACE"

echo "===== MONITORING PODS ====="

kubectl get pods \
    -n "$MONITORING_NAMESPACE" \
    -o wide

echo "===== MONITORING SERVICES ====="

kubectl get services \
    -n "$MONITORING_NAMESPACE"

echo "===== CUSTOM MONITORING RESOURCES ====="

kubectl get servicemonitor devops-java-app \
    -n "$MONITORING_NAMESPACE"

kubectl get configmap devops-java-app-dashboard \
    -n "$MONITORING_NAMESPACE"

kubectl get prometheusrule \
    devops-java-application-alerts \
    devops-infrastructure-alerts \
    -n "$MONITORING_NAMESPACE"

find_service() {
    local suffix="$1"
    local service_name
    local expected_port

    case "$suffix" in
        -prometheus)
            service_name="monitoring-kube-prometheus-prometheus"
            expected_port=9090
            ;;
        -grafana)
            service_name="monitoring-grafana"
            expected_port=80
            ;;
        -alertmanager)
            service_name="monitoring-kube-prometheus-alertmanager"
            expected_port=9093
            ;;
        *)
            echo "Unsupported service: $suffix" >&2
            return 1
            ;;
    esac

    kubectl --request-timeout=15s get service \
        "$service_name" \
        -n "$MONITORING_NAMESPACE" \
        -o json |
        python3 -c '
import json
import sys

service = json.load(sys.stdin)
spec = service["spec"]
port = int(sys.argv[1])

if spec.get("type", "ClusterIP") != "ClusterIP":
    sys.exit("Expected ClusterIP service")

if spec.get("externalIPs"):
    sys.exit("Unexpected external IPs")

if port not in [p["port"] for p in spec["ports"]]:
    sys.exit("Unexpected service port")

print(service["metadata"]["name"])
' "$expected_port"
}

PROM_SERVICE="$(find_service "-prometheus")"
GRAFANA_SERVICE="$(find_service "-grafana")"
ALERT_SERVICE="$(find_service "-alertmanager")"

start_forward() {
    local service="$1"
    local local_port="$2"
    local remote_port="$3"
    local endpoint="$4"

    kubectl port-forward \
        -n "$MONITORING_NAMESPACE" \
        "service/$service" \
        "$local_port:$remote_port" \
        --address 127.0.0.1 \
        > "$WORK_DIR/$service.log" 2>&1 &

    local pid=$!
    PIDS+=("$pid")

    for attempt in $(seq 1 30); do

        if ! kill -0 "$pid" 2>/dev/null; then
            cat "$WORK_DIR/$service.log"
            return 1
        fi

        if grep -q "Forwarding from 127.0.0.1" \
            "$WORK_DIR/$service.log" &&
            curl -fsS --max-time 5 \
                "http://127.0.0.1:$local_port$endpoint" \
                >/dev/null
        then
            echo "[PASS] $service"
            return 0
        fi

        sleep 2
    done

    cat "$WORK_DIR/$service.log"
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    return 1
}

retry_forward() {
    local attempt
    for attempt in 1 2 3; do
        if start_forward "$@"; then
            return 0
        fi
        echo "Port-forward attempt $attempt failed for $1" >&2
        if [[ "$attempt" != 3 ]]; then sleep 5; fi
    done
    return 1
}

echo "===== MONITORING SERVICE HEALTH ====="

retry_forward "$PROM_SERVICE" "$PROM_PORT" 9090 "/-/ready"

retry_forward "$GRAFANA_SERVICE" "$GRAFANA_PORT" 80 "/api/health"

retry_forward "$ALERT_SERVICE" "$ALERT_PORT" 9093 "/-/ready"

if [[ "${1:-}" != "--infrastructure-only" ]]; then
echo "===== PROMETHEUS APPLICATION TARGETS ====="

for attempt in $(seq 1 30); do

    if curl -fsS --max-time 10 \
        "http://127.0.0.1:$PROM_PORT/api/v1/targets" \
        > "$WORK_DIR/targets.json" && python3 - "$WORK_DIR/targets.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as file:
    data = json.load(file)

assert data["status"] == "success"

targets = [
    item for item in data["data"]["activeTargets"]
    if item["labels"].get("namespace") == "devops"
    and item["labels"].get("job") == "devops-java-app"
]

healthy = [
    item for item in targets
    if item["health"] == "up"
]

print("Application targets:", len(targets))
print("Healthy targets:", len(healthy))

for target in targets:
    print(target["scrapeUrl"], target["health"])

sys.exit(
    0 if len(healthy) >= 2 and len(healthy) == len(targets)
    else 1
)
PY
    then
        echo "[PASS] Application scrape targets"
        break
    fi

    if [[ "$attempt" -eq 30 ]]; then
        echo "Application targets are not healthy."
        exit 1
    fi

    sleep 10
done

else
    echo "Application scrape verification deferred until first deployment."
fi

echo "===== VERIFY PROMETHEUS ALERT RULES ====="

for attempt in $(seq 1 30); do
    if curl -fsS --max-time 10 \
    "http://127.0.0.1:$PROM_PORT/api/v1/rules" \
    > "$WORK_DIR/rules.json" &&
    python3 - "$WORK_DIR/rules.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as file:
    data = json.load(file)

assert data["status"] == "success"

expected = {
    "ApplicationUnavailable",
    "ApplicationHighErrorRate",
    "ApplicationHighLatency",
    "ApplicationHighHeapUsage",
    "ApplicationHighCPU",
    "ApplicationHighMemory",
    "ApplicationReplicaMismatch",
    "ApplicationPodCrashLooping",
    "ApplicationHPAMaxReplicas",
    "KubernetesNodeNotReady"
}

rules = {
    rule["name"]: rule
    for group in data["data"]["groups"]
    if group["name"] in {
        "devops-java-application",
        "devops-kubernetes-infrastructure"
    }
    for rule in group["rules"]
}

missing = expected - rules.keys()

assert not missing, f"Missing alert rules: {missing}"

for name in sorted(expected):
    rule = rules[name]

    assert rule["health"] == "ok", (
        f"Rule evaluation failed: {name}"
    )

    print("[PASS]", name, rule.get("state"))

print("Verified custom alert rules:", len(expected))
PY
    then
        break
    fi
    [[ "$attempt" != 30 ]] || { echo "Alert rules did not become healthy"; exit 1; }
    sleep 10
done

echo "===== GRAFANA HEALTH ====="

curl -fsS --max-time 10 \
    "http://127.0.0.1:$GRAFANA_PORT/api/health" \
    > "$WORK_DIR/grafana.json"

python3 - "$WORK_DIR/grafana.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as file:
    data = json.load(file)

assert data["database"] == "ok"

print("[PASS] Grafana database")
print("Grafana version:", data.get("version"))
PY

kubectl -n "$MONITORING_NAMESPACE" get daemonset -l app.kubernetes.io/name=prometheus-node-exporter -o name | grep -q daemonset/
kubectl -n "$MONITORING_NAMESPACE" rollout status daemonset -l app.kubernetes.io/name=prometheus-node-exporter --timeout=300s
kubectl -n "$MONITORING_NAMESPACE" rollout status deployment -l app.kubernetes.io/name=kube-state-metrics --timeout=300s
echo "===== MONITORING VERIFICATION COMPLETE ====="
