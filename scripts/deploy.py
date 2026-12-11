#!/usr/bin/env python3
"""Two-section local Terraform input launcher; no infrastructure changes of its own."""
import argparse
from decimal import Decimal, InvalidOperation
import getpass
import os
from pathlib import Path
import re
import subprocess
import sys
import warnings

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

ROOT = Path(__file__).resolve().parents[1]
SDK = Config(connect_timeout=5, read_timeout=15, retries={"total_max_attempts": 2})
EMAIL = re.compile(r"[^@\s]+@[^@\s]+\.[^@\s]+")
REGION = re.compile(r"[a-z]{2}-[a-z]+-[0-9]+")
ACCESS = re.compile(r"[A-Z0-9]{20}")
SECRET = re.compile(r"[A-Za-z0-9/+=]{40}")
INPUTS = ("aws_region", "aws_access_key", "aws_secret_key", "enable_infrastructure",
          "enable_notifications", "notification_email", "enable_cost_optimization",
          "daily_budget_usd", "monthly_budget_usd", "expected_account_id")


def ask(label, valid, default=None, secret=False):
    while True:
        prompt = label + (f" [{default}]" if default is not None else "") + ": "
        if secret:
            # Never fall back to an echoing prompt on unsupported terminals.
            with warnings.catch_warnings():
                warnings.simplefilter("error", getpass.GetPassWarning)
                value = getpass.getpass(prompt)
        else:
            value = input(prompt)
        if value == "" and default is not None:
            value = default
        if value == value.strip() and valid(value):
            return value
        print("[ERROR] Invalid or empty value. Please enter again.")


def yesno(label, default="yes"):
    return ask(label, lambda v: v.lower() in ("yes", "no", "y", "n"), default).lower() in ("yes", "y")


def valid_budget(value):
    try:
        amount = Decimal(value)
        return (bool(re.fullmatch(r"[0-9]+(?:\.[0-9]{1,2})?", value))
                and amount.is_finite() and amount > 0)
    except InvalidOperation:
        return False


def safe_environment():
    # Prevent inherited flags from silently enabling targeting, auto-approval,
    # alternate state files, debug traces, or unexpected provider endpoints.
    blocked = ("TF_CLI_ARGS", "TF_LOG", "AWS_ENDPOINT_URL")
    if any(v and k.startswith(blocked) for k, v in os.environ.items()):
        raise RuntimeError("Clear Terraform CLI/log overrides and custom AWS endpoints first.")
    if any(os.environ.get(k) for k in ("AWS_SESSION_TOKEN", "AWS_SECURITY_TOKEN")):
        raise RuntimeError("Clear stale session tokens; this project uses dedicated IAM user credentials.")
    if os.environ.get("TF_DATA_DIR") or os.environ.get("TF_WORKSPACE"):
        raise RuntimeError("Clear alternate Terraform data/workspace overrides first.")
    return os.environ.copy()


def tf_read(env, *args):
    result = subprocess.run(["terraform", *args], cwd=ROOT, env=env,
                            capture_output=True, text=True, timeout=45)
    if result.returncode:
        raise RuntimeError("Cannot inspect local Terraform configuration/state; run terraform init and resolve errors.")
    return result.stdout.strip()


def existing_account(env):
    # Only named outputs; never print or dump state. Empty state is allowed.
    if tf_read(env, "workspace", "show") != "default":
        raise RuntimeError("Use the original default Terraform workspace.")
    if (ROOT / ".terraform" / "terraform.tfstate").exists():
        raise RuntimeError("This launcher supports the project root local backend only; use native Terraform for another backend.")
    addresses = tf_read(env, "state", "list").splitlines() if (ROOT / "terraform.tfstate").exists() else []
    if not addresses:
        return None, None
    account = tf_read(env, "output", "-raw", "expected_account_id")
    arn = tf_read(env, "output", "-raw", "eks_cluster_arn")
    match = re.fullmatch(r"arn:aws:eks:([^:]+):([0-9]{12}):cluster/devops-[a-f0-9]{12}-eks", arn)
    if not match or match[2] != account:
        raise RuntimeError("Existing deployment identity is incomplete; use the recovery procedure.")
    if tf_read(env, "output", "-raw", "deployment_status") != "APPLICATION_READINESS_VERIFIED":
        raise RuntimeError("Deployment is not ready; use the existing recovery or teardown procedure.")
    return account, match[1]


def authenticate(region, access, secret):
    session = boto3.Session(aws_access_key_id=access, aws_secret_access_key=secret, region_name=region)
    identity = session.client("sts", config=SDK).get_caller_identity()
    account = identity["Account"]
    if not re.fullmatch(r"[0-9]{12}", account) or not identity["Arn"].startswith(f"arn:aws:iam::{account}:user/"):
        raise RuntimeError("Use a dedicated commercial AWS IAM user, not root or an assumed role.")
    regions = session.client("ec2", config=SDK).describe_regions(AllRegions=False)["Regions"]
    if region not in {item["RegionName"] for item in regions}:
        raise RuntimeError("Region is not enabled for this AWS account.")
    return account


def collect(env):
    prior_account, prior_region = existing_account(env)
    print("=" * 52 + "\n              AWS DEVOPS PLATFORM\n" + "=" * 52)
    print("\nSTEP 1 — AWS AUTHENTICATION")
    region = ask("AWS Region", lambda v: bool(REGION.fullmatch(v)), prior_region or "us-east-1")
    if prior_region and region != prior_region:
        raise RuntimeError("Region differs from the existing deployment.")
    access = ask("AWS Access Key ID", lambda v: bool(ACCESS.fullmatch(v)) and v.startswith("AKIA"), secret=True)
    print("[PASS] Access key provided: " + "*" * 16 + access[-4:])
    secret = ask("AWS Secret Access Key", lambda v: bool(SECRET.fullmatch(v)), secret=True)
    print("[PASS] Secret key provided (40 characters; hidden)")
    account = authenticate(region, access, secret)
    if prior_account and prior_account != account:
        raise RuntimeError("AWS credentials belong to a different account than the deployed state.")
    print("[PASS] AWS credentials validated")
    print("[PASS] AWS account identified: " + "*" * 8 + account[-4:])
    print("[PASS] AWS region validated")

    print("\nSTEP 2 — DEPLOYMENT CONFIGURATION")
    if not yesno("Enable Infrastructure"):
        print("Infrastructure not authorized. No Terraform operation started.")
        return None
    notifications = yesno("Enable SNS Notifications")
    # Cost alerts require an email even when pipeline SNS is disabled.
    email = ask("Notification Email", lambda v: bool(EMAIL.fullmatch(v)) or (not notifications and v == "none"))
    print("[PASS] Email provided: " + email)
    cost = yesno("Enable Cost Optimization")
    if cost and email == "none":
        email = ask("Cost alert email", lambda v: bool(EMAIL.fullmatch(v)))
        print("[PASS] Email provided: " + email)
    daily = ask("Daily Budget USD", valid_budget, "5") if cost else "0"
    monthly = ask("Monthly Budget USD", valid_budget, "20") if cost else "0"
    print("\n[PASS] All required inputs provided")
    print("Region: " + region + " | Account: ********" + account[-4:])
    print("Access key: ****************" + access[-4:] + " | Secret: [PROTECTED]")
    print("SNS: " + ("enabled" if notifications else "disabled") + " | Email: " + email)
    print("Cost alerts: " + ("enabled" if cost else "disabled") + f" | Daily: USD {daily} | Monthly: USD {monthly}")
    print("Budget alerts are not spending limits. Review Terraform's actual resource changes.")
    if not yesno("Proceed with Terraform?", "no"):
        return None
    return dict(zip(INPUTS, (region, access, secret, "true",
                             str(notifications).lower(), email, str(cost).lower(),
                             daily, monthly, account)))


def run(mode):
    env = safe_environment()
    if not sys.stdin.isatty():
        raise RuntimeError("Run in an interactive terminal for protected input.")
    inputs = collect(env)
    if inputs is None:
        return 0
    # Explicit runtime inputs only in child environment, not argv or files.
    env.update({"TF_VAR_" + k: v for k, v in inputs.items()})
    env["TF_VAR_prepare_destroy"] = "false"
    env["TF_VAR_delete_log_archive"] = "false"
    # Reject automatic variable files: they take precedence over TF_VAR values.
    files = [ROOT / "terraform.tfvars", ROOT / "terraform.tfvars.json"]
    files += list(ROOT.glob("*.auto.tfvars")) + list(ROOT.glob("*.auto.tfvars.json"))
    if any(p.exists() for p in files):
        raise RuntimeError("Automatic variable files can override reviewed inputs; move them out of the root before using this launcher.")
    env["AWS_ACCESS_KEY_ID"] = inputs["aws_access_key"]
    env["AWS_SECRET_ACCESS_KEY"] = inputs["aws_secret_key"]
    env["AWS_DEFAULT_REGION"] = inputs["aws_region"]
    env["AWS_REGION"] = inputs["aws_region"]
    print("\nStarting Terraform...\n", flush=True)
    # Terraform retains its native refresh details and explicit apply approval.
    # Do not use -auto-approve or swallow diagnostics.
    result = subprocess.run(["terraform", mode, "-input=false"] if mode == "plan"
                            else ["terraform", "apply"], cwd=ROOT, env=env)
    if result.returncode == 0 and mode == "apply":
        subprocess.run(["terraform", "output", "-raw", "platform_summary"], cwd=ROOT, env=env)
    return result.returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("plan", "apply"))
    args = parser.parse_args()
    try:
        return run(args.mode)
    except (KeyboardInterrupt, EOFError):
        print("\nOperation cancelled.")
        return 130
    except ClientError as exc:
        print("[ERROR] AWS validation failed: " + exc.response["Error"]["Code"], file=sys.stderr)
    except (BotoCoreError, getpass.GetPassWarning, OSError, subprocess.SubprocessError) as exc:
        print("[ERROR] " + type(exc).__name__, file=sys.stderr)
    except RuntimeError as exc:
        print("[ERROR] " + str(exc), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
