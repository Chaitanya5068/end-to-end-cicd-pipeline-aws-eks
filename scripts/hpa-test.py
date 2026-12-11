#!/usr/bin/env python3
"""Explicit bounded HPA acceptance test on the deployed private EKS cluster."""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import secrets
import shlex
import subprocess
import sys
import time

import boto3
from botocore.exceptions import BotoCoreError, ClientError

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("eks_context", ROOT / "scripts/eks-context.py")
context = importlib.util.module_from_spec(spec)
spec.loader.exec_module(context)


def command(ctx, name, duration, workers, commit, qps=900):
    if not re.fullmatch(r"devops-hpa-[a-f0-9]{12}", name) or not re.fullmatch(r"[a-f0-9]{12}", commit):
        raise RuntimeError("Invalid test identity")
    if not 60 <= duration <= 600 or not 1 <= workers <= 30 or not 100 <= qps <= 1200:
        raise RuntimeError("Invalid load bounds")
    pre = context.remote_command(ctx[1], ctx[2], False).replace(
        "exec bash scripts/verify-eks-context.sh", "bash scripts/verify-eks-context.sh >/dev/null")
    source = (ROOT / "scripts/hpa-test-remote.py").read_text(encoding="utf-8")
    return pre + "\npython3 - " + shlex.join([name, str(duration), str(workers), commit, str(qps)]) + " <<'HPA_PY'\n" + source + "\nHPA_PY\n"


def run(ssm, ctx, name, duration, workers, commit, qps=900):
    seconds = duration + 960
    cid = ssm.send_command(InstanceIds=[ctx[3]], DocumentName="AWS-RunShellScript",
        Comment="Bounded application HPA acceptance test", TimeoutSeconds=60,
        Parameters={"commands": [command(ctx, name, duration, workers, commit, qps)],
                    "executionTimeout": [str(seconds)]})["Command"]["CommandId"]
    print("Test Job:", name, "| SSM command:", cid, flush=True)
    done = False
    seen = set()
    try:
        deadline = time.monotonic() + seconds + 90
        while time.monotonic() < deadline:
            try:
                result = ssm.get_command_invocation(CommandId=cid, InstanceId=ctx[3])
            except ClientError as exc:
                if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                    raise
                time.sleep(10)
                continue
            final = None
            for line in result.get("StandardOutputContent", "").splitlines():
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if not isinstance(row, dict):
                    continue
                if row.get("phase") == "result":
                    final = row
                if line not in seen:
                    print(json.dumps(row), flush=True)
                    seen.add(line)
            if result["Status"] in context.TERMINAL:
                done = True
                if result["Status"] == "Success" and result.get("ResponseCode") == 0 and final and final.get("passed") is True:
                    print("[PASS] HPA scale-up, balanced replicas, sampled health, cleanup and scale-down verified")
                    return 0
                print("[FAIL] Test did not establish all acceptance criteria. Inspect evidence above and SSM invocation.")
                return 1
            time.sleep(10)
        raise RuntimeError("SSM test timed out")
    finally:
        if not done:
            try:
                ssm.cancel_command(CommandId=cid, InstanceIds=[ctx[3]])
            except (ClientError, BotoCoreError):
                pass
            print("[WARN] Cleanup not verified after interruption. Job deadline/TTL bound its lifetime; inspect the named Job.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--duration", type=int, default=300)
    parser.add_argument("--workers", type=int, default=20)
    parser.add_argument("--qps", type=int, default=900, help="Maximum requested requests/sec, 100-1200")
    parser.add_argument("--confirm", action="store_true", help="Explicitly authorize temporary load")
    args = parser.parse_args()
    if not args.confirm:
        parser.error("--confirm is required; do not run during rollout or teardown")
    if not re.fullmatch(r"[a-f0-9]{12}", args.commit) or not 60 <= args.duration <= 600 or not 1 <= args.workers <= 30 or not 100 <= args.qps <= 1200:
        parser.error("Expected 12-character commit, duration 60-600, workers 1-30, qps 100-1200")
    try:
        ctx = context.discover()
        session = boto3.Session(region_name=ctx[1])
        context.verify(session, ctx)
        return run(session.client("ssm", config=context.SDK), ctx, "devops-hpa-" + secrets.token_hex(6),
                   args.duration, args.workers, args.commit, args.qps)
    except KeyboardInterrupt:
        return 130
    except ClientError as exc:
        print("[ERROR]", exc.operation_name, exc.response["Error"]["Code"], file=sys.stderr)
    except (RuntimeError, BotoCoreError, OSError, subprocess.SubprocessError, KeyError) as exc:
        print("[ERROR]", str(exc) if isinstance(exc, RuntimeError) else type(exc).__name__, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
