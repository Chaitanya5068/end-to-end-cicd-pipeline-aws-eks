#!/usr/bin/env python3
"""Open private platform dashboards via bounded, authenticated SSM tunnels."""
import argparse
import json
import os
from pathlib import Path
import re
import secrets
import shlex
import shutil
import socket
import subprocess
import sys
import time
import urllib.request
import webbrowser

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

ROOT = Path(__file__).resolve().parents[1]
# Local port, output name, Kubernetes service (if any), remote service port, health path.
SERVICES = {
    "jenkins": (8080, "jenkins_url", None, 8080, "/login"),
    "sonarqube": (9000, "sonarqube_url", None, 9000, "/api/system/status"),
    "grafana": (3000, "grafana_dashboard_url", "monitoring-grafana", 80, "/api/health"),
    "prometheus": (9090, "prometheus_url", "monitoring-kube-prometheus-prometheus", 9090, "/-/ready"),
    "alertmanager": (9093, "alertmanager_url", "monitoring-kube-prometheus-alertmanager", 9093, "/-/ready"),
}
SDK = Config(connect_timeout=5, read_timeout=15, retries={"total_max_attempts": 2})
SESSION_ENV = "AWS_SSM_START_SESSION_RESPONSE"


def output(name):
    # Read named non-sensitive outputs only, never dump the entire state.
    result = subprocess.run(["terraform", "output", "-raw", name], cwd=ROOT,
                            capture_output=True, text=True, timeout=30, check=True)
    return result.stdout.strip()


def plugin_path():
    plugin = shutil.which("session-manager-plugin")
    if not plugin:
        raise RuntimeError("Session Manager plugin is missing from PATH")
    version = subprocess.check_output([plugin, "--version"], text=True, timeout=10).strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+\.\d+", version) or tuple(map(int, version.split("."))) < (1, 2, 536, 0):
        raise RuntimeError("Session Manager plugin 1.2.536.0 or newer is required")
    return plugin


def deployment():
    account = output("expected_account_id")
    ident = output("deployment_id")
    arn = output("eks_cluster_arn")
    match = re.fullmatch(r"arn:aws:eks:([a-z]{2}-[a-z]+-\d+):(\d{12}):cluster/(devops-[a-f0-9]{12}-eks)", arn)
    if (not match or not re.fullmatch(r"[a-f0-9]{12}", ident)
            or match[2] != account or match[3] != f"devops-{ident}-eks"):
        raise RuntimeError("Terraform deployment identity is invalid")
    if output("deployment_status") != "APPLICATION_READINESS_VERIFIED":
        raise RuntimeError("Deployment is not ready or is preparing for destruction")
    targets = {name: output(name + "_instance_id") for name in ("jenkins", "bootstrap")}
    if not all(re.fullmatch(r"i-[a-f0-9]{17}", value) for value in targets.values()):
        raise RuntimeError("Invalid Terraform instance ID")
    return account, match[1], match[3], targets


def ensure_local_port(port):
    # Refuse to reuse an existing local service/tunnel. The plugin also binds locally.
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", port))


def forward_command(region, cluster, service, remote, service_port, seconds):
    # All arguments are fixed selections or validated deployment metadata.
    # A foreground timeout bounds the process even if SSM cancellation fails.
    command = [
        "timeout", "--kill-after=5s", str(seconds), "/usr/local/bin/kubectl",
        "-n", "monitoring", "port-forward", "service/" + service,
        f"{remote}:{service_port}", "--address", "127.0.0.1",
    ]
    return ("set -eu\n"
            "export KUBECONFIG=/root/.kube/config\n"
            f"export AWS_REGION={shlex.quote(region)} EKS_CLUSTER={shlex.quote(cluster)}\n"
            "bash /opt/eks-bootstrap/scripts/verify-eks-context.sh >/dev/null\n"
            + "exec " + shlex.join(command))


def session_arguments(plugin, ssm, request, response, region):
    # Modern plugin supports an environment variable instead of putting tokens in argv.
    env = os.environ.copy()
    env[SESSION_ENV] = json.dumps({k: response[k] for k in ("SessionId", "TokenValue", "StreamUrl")})
    return ([plugin, SESSION_ENV, region, "StartSession", "", json.dumps(request),
             ssm.meta.endpoint_url], env)


def wait_http(process, port, path, deadline, ssm, command_id=None, target=None):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError("Session Manager plugin exited before dashboard became ready")
        if command_id:
            try:
                status = ssm.get_command_invocation(CommandId=command_id, InstanceId=target)["Status"]
            except ClientError as exc:
                if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                    raise
                status = "Pending"
            if status not in ("Pending", "InProgress", "Delayed"):
                raise RuntimeError("Kubernetes port-forward ended: " + status)
        try:
            with opener.open(f"http://127.0.0.1:{port}{path}", timeout=3) as response:
                if response.status == 200:
                    return
        except (OSError, urllib.error.URLError):
            pass
        time.sleep(2)
    raise RuntimeError("Dashboard readiness timed out; verify SSM permissions and service health")


class Tunnels:
    def __init__(self, ssm):
        self.ssm = ssm
        self.commands = []
        self.sessions = []
        self.processes = []

    @staticmethod
    def error_label(exc):
        # Never print API response bodies, session tokens or command output.
        return exc.response["Error"]["Code"] if isinstance(exc, ClientError) else type(exc).__name__

    def active_owned_sessions(self):
        owned = set(self.sessions)
        active = set()
        for page in self.ssm.get_paginator("describe_sessions").paginate(State="Active"):
            active.update(item["SessionId"] for item in page["Sessions"]
                          if item["SessionId"] in owned)
        return active

    def close(self):
        warnings = 0
        session_errors = {}
        command_errors = {}
        # Ctrl+C can close the plugin session before TerminateSession runs.
        # Record errors, then confirm actual state rather than assuming failure.
        for session_id in reversed(self.sessions):
            try:
                self.ssm.terminate_session(SessionId=session_id)
            except Exception as exc:
                session_errors[session_id] = self.error_label(exc)
        for process in reversed(self.processes):
            try:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(timeout=5)
            except Exception as exc:
                warnings += 1
                print("Local plugin cleanup unconfirmed: " + self.error_label(exc), file=sys.stderr)
        for command_id, target in reversed(self.commands):
            try:
                self.ssm.cancel_command(CommandId=command_id, InstanceIds=[target])
            except Exception as exc:
                command_errors[command_id] = self.error_label(exc)

        # Verify only sessions/commands created by this launcher. Never cancel
        # unrelated SSM activity. Retry status queries to allow async cleanup.
        pending_sessions = set(self.sessions)
        pending_commands = dict(self.commands)
        command_terminal = {"Success", "Cancelled", "Failed", "TimedOut"}
        for attempt in range(5):
            if pending_sessions:
                try:
                    pending_sessions = self.active_owned_sessions()
                except Exception as exc:
                    for sid in pending_sessions:
                        session_errors[sid] = self.error_label(exc)
            for command_id, target in list(pending_commands.items()):
                try:
                    state = self.ssm.get_command_invocation(
                        CommandId=command_id, InstanceId=target)["Status"]
                    if state in command_terminal:
                        del pending_commands[command_id]
                    else:
                        command_errors[command_id] = state
                except Exception as exc:
                    command_errors[command_id] = self.error_label(exc)
            if not pending_sessions and not pending_commands:
                break
            if attempt != 4:
                time.sleep(2)

        for sid in sorted(pending_sessions):
            warnings += 1
            print("SSM session cleanup unconfirmed: " + session_errors.get(sid, "still active"),
                  file=sys.stderr)
        for command_id in sorted(pending_commands):
            warnings += 1
            print("Remote port-forward cleanup unconfirmed: " + command_errors.get(command_id, "unknown"),
                  file=sys.stderr)
        if warnings:
            print(f"Cleanup warnings: {warnings}; inspect SSM active sessions/commands. Remote forwards have a bounded lifetime.",
                  file=sys.stderr)
        elif self.sessions or self.commands:
            print(f"Cleanup verified: {len(self.sessions)} sessions inactive, "
                  f"{len(self.commands)} remote commands terminal.")
        return warnings

    def open(self, name, plugin, region, cluster, targets, seconds):
        port, output_name, service, service_port, health = SERVICES[name]
        url = output(output_name)
        expected = f"http://localhost:{port}" + ("/d/devops-java-app-overview" if name == "grafana" else "")
        if url != expected:
            raise RuntimeError("Unexpected dashboard output; review Terraform state")
        ensure_local_port(port)
        target = targets["bootstrap" if service else "jenkins"]
        remote = service_port
        command_id = None
        if service:
            # Random high port avoids sharing a remote forward with another operator.
            remote = 20000 + secrets.randbelow(30000)
            command = self.ssm.send_command(
                InstanceIds=[target], DocumentName="AWS-RunShellScript",
                Comment="Temporary private dashboard port-forward",
                TimeoutSeconds=60,
                Parameters={"commands": [forward_command(region, cluster, service, remote,
                                                          service_port, seconds)],
                            "executionTimeout": [str(seconds + 90)]},
            )
            command_id = command["Command"]["CommandId"]
            self.commands.append((command_id, target))
            # Allow the remote kubectl context check and forward to start before connecting.
            deadline = time.monotonic() + 90
            while time.monotonic() < deadline:
                try:
                    state = self.ssm.get_command_invocation(CommandId=command_id, InstanceId=target)["Status"]
                except ClientError as exc:
                    if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                        raise
                    state = "Pending"
                if state == "InProgress":
                    break
                if state not in ("Pending", "Delayed"):
                    raise RuntimeError("Remote port-forward failed: " + state)
                time.sleep(2)
            else:
                raise RuntimeError("Remote port-forward did not start")
        request = {"Target": target, "DocumentName": "AWS-StartPortForwardingSession",
                   "Parameters": {"portNumber": [str(remote)], "localPortNumber": [str(port)]}}
        response = self.ssm.start_session(**request)
        self.sessions.append(response["SessionId"])
        args, env = session_arguments(plugin, self.ssm, request, response, region)
        process = subprocess.Popen(args, env=env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.processes.append(process)
        wait_http(process, port, health, time.monotonic() + 120, self.ssm, command_id, target)
        print(f"[READY] {name}: {url}", flush=True)
        return url


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dashboard", choices=[*SERVICES, "all"])
    parser.add_argument("--minutes", type=int, default=30, choices=range(5, 61),
                        metavar="5-60")
    parser.add_argument("--no-browser", action="store_true")
    parser.add_argument("--no-credentials", action="store_true", help="Disable interactive password clipboard menu")
    args = parser.parse_args()
    tunnels = None
    status = 0
    try:
        plugin = plugin_path()
        account, region, cluster, targets = deployment()
        session = boto3.Session(region_name=region)
        if session.client("sts", config=SDK).get_caller_identity()["Account"] != account:
            raise RuntimeError("AWS identity differs from deployed Terraform account")
        ssm = session.client("ssm", config=SDK)
        names = list(SERVICES) if args.dashboard == "all" else [args.dashboard]
        for name in names:
            ensure_local_port(SERVICES[name][0])
        tunnels = Tunnels(ssm)
        urls = {}
        for name in names:
            url = tunnels.open(name, plugin, region, cluster, targets, args.minutes * 60)
            urls[name] = url
            if not args.no_browser:
                webbrowser.open(url, new=2)
        print("Tunnels active. Keep this terminal open; Ctrl+C closes them.", flush=True)
        deadline = time.monotonic() + args.minutes * 60
        if os.name == "nt" and sys.stdin.isatty() and not args.no_credentials:
            from dashboard_credentials import run_menu
            run_menu(tunnels, ssm, region, cluster, targets, names, urls, deadline)
        else:
            while time.monotonic() < deadline:
                if any(p.poll() is not None for p in tunnels.processes):
                    raise RuntimeError("A tunnel closed; rerun to reconnect")
                time.sleep(1)
    except KeyboardInterrupt:
        print("\nClosing dashboard tunnels.")
    except RuntimeError as exc:
        print("Dashboard access failed: " + str(exc), file=sys.stderr)
        status = 1
    except ClientError as exc:
        print("AWS request failed: " + exc.operation_name + " / " + exc.response["Error"]["Code"],
              file=sys.stderr)
        status = 1
    except Exception as exc:
        print("Dashboard access failed: " + type(exc).__name__, file=sys.stderr)
        status = 1
    finally:
        if tunnels and tunnels.close():
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main())
