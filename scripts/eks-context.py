#!/usr/bin/env python3
"""Discover the deployed EKS context and run read-only checks over SSM."""
import argparse
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

ROOT = Path(__file__).resolve().parents[1]
SDK = Config(connect_timeout=5, read_timeout=15, retries={"total_max_attempts": 2})
TERMINAL = {"Success", "Cancelled", "Failed", "TimedOut"}


def read_tf(*args):
    return subprocess.run(["terraform", *args], cwd=ROOT, capture_output=True,
                          text=True, check=True, timeout=30).stdout.strip()


def discover():
    if any(v and k.startswith(("TF_CLI_ARGS", "TF_LOG", "AWS_ENDPOINT_URL"))
           for k, v in os.environ.items()):
        raise RuntimeError("Clear injected Terraform flags, debug logging and custom endpoints.")
    if os.environ.get("TF_DATA_DIR") or os.environ.get("TF_WORKSPACE"):
        raise RuntimeError("Clear alternate Terraform workspace/data settings.")
    if read_tf("workspace", "show") != "default":
        raise RuntimeError("Use the default project workspace.")
    def output(name):
        return read_tf("output", "-raw", name)
    account, deployment, arn = (output(k) for k in
                                ("expected_account_id", "deployment_id", "eks_cluster_arn"))
    match = re.fullmatch(r"arn:aws:eks:([a-z]{2}-[a-z]+-[0-9]+):([0-9]{12}):cluster/(devops-[a-f0-9]{12}-eks)", arn)
    if (not match or not re.fullmatch(r"[a-f0-9]{12}", deployment)
            or match[2] != account or match[3] != f"devops-{deployment}-eks"
            or output("eks_cluster_name") != match[3]):
        raise RuntimeError("Terraform EKS identity mismatch.")
    if output("deployment_status") != "APPLICATION_READINESS_VERIFIED":
        raise RuntimeError("Deployment is not ready for operational checks.")
    target = output("bootstrap_instance_id")
    if not re.fullmatch(r"i-[a-f0-9]{17}", target):
        raise RuntimeError("Invalid bootstrap instance ID.")
    return account, match[1], match[3], target, arn


def remote_command(region, cluster, monitoring):
    if not re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", region) or not re.fullmatch(r"devops-[a-f0-9]{12}-eks", cluster):
        raise RuntimeError("Invalid context arguments.")
    script = "verify-monitoring.sh" if monitoring else "verify-eks-context.sh"
    return ("set -eu\n"
            "export KUBECONFIG=/root/.kube/config\n"
            f"export AWS_REGION={shlex.quote(region)} EKS_CLUSTER={shlex.quote(cluster)}\n"
            "cd /opt/eks-bootstrap\n"
            f"exec bash scripts/{script}")


def verify(session, context, monitoring=False):
    account, region, cluster, target, arn = context
    if session.client("sts", config=SDK).get_caller_identity()["Account"] != account:
        raise RuntimeError("AWS identity differs from Terraform account.")
    live = session.client("eks", config=SDK).describe_cluster(name=cluster)["cluster"]
    network = live["resourcesVpcConfig"]
    if (live["arn"] != arn or live["status"] != "ACTIVE"
            or network.get("endpointPrivateAccess") is not True
            or network.get("endpointPublicAccess") is not False):
        raise RuntimeError("Live EKS identity or private endpoint policy mismatch.")
    print(f"[PASS] AWS account verified: ********{account[-4:]}")
    print(f"[PASS] Discovered region: {region}")
    print(f"[PASS] Discovered EKS cluster: {cluster}")
    print("[PASS] EKS ACTIVE, private-only endpoint")
    ssm = session.client("ssm", config=SDK)
    seconds = 1200 if monitoring else 120
    command_id = ssm.send_command(
        InstanceIds=[target], DocumentName="AWS-RunShellScript",
        Comment="Read-only project EKS verification", TimeoutSeconds=60,
        Parameters={"commands": [remote_command(region, cluster, monitoring)],
                    "executionTimeout": [str(seconds)]})["Command"]["CommandId"]
    print("[INFO] Running existing context checks on bootstrap instance", flush=True)
    deadline = time.monotonic() + seconds + 90
    finished = False
    try:
        while time.monotonic() < deadline:
            try:
                result = ssm.get_command_invocation(CommandId=command_id, InstanceId=target)
            except ClientError as exc:
                if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                    raise
                time.sleep(3)
                continue
            status = result["Status"]
            if status in TERMINAL:
                finished = True
                if status != "Success" or result.get("ResponseCode") != 0:
                    raise RuntimeError("Remote verification failed: " + status
                                       + ". Inspect the SSM command invocation.")
                stdout = result.get("StandardOutputContent", "")
                required = ("[PASS] EKS cluster ACTIVE", "[PASS] Private-only endpoint",
                            "[PASS] Certificate authority verified", "[PASS] TLS server identity verified",
                            "[PASS] Kubernetes API reachable")
                if not all(marker in stdout for marker in required):
                    raise RuntimeError("Remote context verification evidence is incomplete.")
                if monitoring and "===== MONITORING VERIFICATION COMPLETE =====" not in stdout:
                    raise RuntimeError("Monitoring verification evidence is incomplete.")
                # Only emit known check markers; never dump raw remote diagnostics.
                for marker in required:
                    print(marker)
                if monitoring:
                    print("[PASS] Monitoring verification completed")
                return
            time.sleep(3)
        raise RuntimeError("Remote verification timed out.")
    finally:
        if not finished:
            try:
                ssm.cancel_command(CommandId=command_id, InstanceIds=[target])
            except (BotoCoreError, ClientError):
                print("[WARN] Cancellation unconfirmed; remote command has a bounded timeout.", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("check", choices=("context", "monitoring"), nargs="?", default="context")
    args = parser.parse_args()
    try:
        context = discover()
        verify(boto3.Session(region_name=context[1]), context, args.check == "monitoring")
        return 0
    except KeyboardInterrupt:
        print("\nVerification cancelled.")
        return 130
    except ClientError as exc:
        print("[ERROR] " + exc.operation_name + ": " + exc.response["Error"]["Code"], file=sys.stderr)
    except RuntimeError as exc:
        print("[ERROR] " + str(exc), file=sys.stderr)
    except (BotoCoreError, subprocess.SubprocessError, OSError, KeyError) as exc:
        print("[ERROR] " + type(exc).__name__, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
