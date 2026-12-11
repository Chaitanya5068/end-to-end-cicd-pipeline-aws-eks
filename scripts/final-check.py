#!/usr/bin/env python3
"""Read-only final platform and recovery inventory. No apply, backup creation or deletion."""
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import urllib.request

import boto3
from botocore.exceptions import ClientError, BotoCoreError

ROOT = Path(__file__).resolve().parents[1]


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


context = load("context", "eks-context.py")
recovery = load("recovery", "recovery.py")


def output(name):
    return context.read_tf("output", "-raw", name)


def check_archive(s3, bucket, account, region, deployment, tag):
    if not re.fullmatch(r"[a-f0-9]{12}-[0-9]+-[a-f0-9]{8}", tag):
        raise ValueError("Invalid deployed release tag")
    prefix = "recovery/releases/" + tag
    owner = {"Bucket": bucket, "ExpectedBucketOwner": account}
    with s3.get_object(**owner, Key=prefix + "/manifest.json")["Body"] as stream:
        manifest = json.load(stream)
    expected = f"{account}.dkr.ecr.{region}.amazonaws.com/devops-{deployment}-java-app:{tag}"
    if (manifest.get("account") != account or manifest.get("region") != region
            or manifest.get("image") != expected or manifest.get("archive_key") != prefix + "/image.tar.gz"
            or not re.fullmatch(r"[a-f0-9]{64}", manifest.get("sha256", ""))
            or not re.fullmatch(r"sha256:[a-f0-9]{64}", manifest.get("ecr_digest", ""))
            or not re.fullmatch(r"[a-f0-9]{40}", manifest.get("commit", ""))
            or not manifest["commit"].startswith(tag[:12])):
        raise ValueError("Release manifest identity mismatch")
    head = s3.head_object(**owner, Key=manifest["archive_key"])
    if (head["ContentLength"] != manifest.get("size") or head["ContentLength"] <= 0
            or head.get("Metadata", {}).get("sha256") != manifest["sha256"]
            or head.get("ServerSideEncryption") not in ("AES256", "aws:kms", "aws:kms:dsse")):
        raise ValueError("Archive metadata mismatch")
    print("[PASS] Current release archive exists; size, checksum metadata and encryption match")
    print("Release:", tag, "| bytes:", head["ContentLength"])
    return manifest


def inventory(backup, vault, volume, plan, owned):
    selections = [s for p in recovery.pages(backup, "list_backup_selections", BackupPlanId=plan)
                  for s in p["BackupSelectionsList"]]
    jobs = [j for p in recovery.pages(backup, "list_backup_jobs", ByBackupVaultName=vault)
            for j in p["BackupJobs"] if owned or j.get("ResourceArn") == volume]
    points = [p for page in recovery.pages(backup, "list_recovery_points_by_backup_vault", BackupVaultName=vault)
              for p in page["RecoveryPoints"]]
    active = sum(j.get("State") not in recovery.TERMINAL for j in jobs)
    print("Backup selections:", len(selections), "| active jobs:", active,
          "| vault recovery points:", len(points))
    if active or (owned and points):
        print("[BLOCKER] Resolve active jobs or owned recovery points before final destruction.")
        return False
    print("[PASS] No observed active backup jobs or owned recovery points")
    print("[INFO] Preparation must still remove the selection and final guard must recheck.")
    if not any(p.get("ResourceArn") == volume and p.get("Status") == "COMPLETED" for p in points):
        print("[LIMITATION] No completed Jenkins EBS recovery point verified; restore not exercised.")
    return True


def main():
    ctx = context.discover()
    account, region, cluster, _, _ = ctx
    deployment = cluster.removeprefix("devops-").removesuffix("-eks")
    session = boto3.Session(region_name=region)
    context.verify(session, ctx, monitoring=True)
    base = output("application_health_url").removesuffix("/api/health")
    if not re.fullmatch(r"http://[a-zA-Z0-9.-]+\.elb\.amazonaws\.com", base):
        raise ValueError("Unexpected application endpoint")
    def fetch(path):
        with urllib.request.urlopen(base + path, timeout=10) as stream:
            return json.load(stream)
    health, info, version = fetch("/api/health"), fetch("/api/info"), fetch("/api/version")
    tag = version["version"]
    if health.get("status") != "UP" or info.get("status") != "RUNNING" or info.get("version") != tag or info.get("region") != region or info.get("application") != "devops-java-app":
        raise ValueError("Application health or identity mismatch")
    print("[PASS] Public application health and identity")
    bucket = output("logs_bucket_name")
    if bucket != f"devops-{deployment}-{account}-logs":
        raise ValueError("Unexpected archive bucket")
    vault, volume, plan = (output(k) for k in ("recovery_backup_vault", "recovery_volume_arn", "recovery_backup_plan_id"))
    if not re.fullmatch(rf"arn:aws:ec2:{region}:{account}:volume/vol-[a-f0-9]+", volume):
        raise ValueError("Unexpected protected volume")
    manifest = check_archive(session.client("s3", config=context.SDK), bucket, account, region, deployment, tag)
    ecr = session.client("ecr", config=context.SDK).describe_images(repositoryName=f"devops-{deployment}-java-app",
                        imageIds=[{"imageTag": tag}])["imageDetails"]
    if len(ecr) != 1 or ecr[0]["imageDigest"] != manifest["ecr_digest"]:
        raise ValueError("ECR digest mismatch")
    print("[PASS] Current ECR release digest matches backup manifest")
    safe = inventory(session.client("backup", config=context.SDK), vault, volume, plan, vault == f"devops-{deployment}-recovery")
    print("[LIMITATION] Archive metadata checked; not a full archive download or restore test.")
    return 0 if safe else 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ClientError as exc:
        print("[ERROR]", exc.operation_name, exc.response["Error"]["Code"], file=sys.stderr)
    except (RuntimeError, ValueError, KeyError, OSError, BotoCoreError, subprocess.SubprocessError) as exc:
        print("[ERROR]", type(exc).__name__, file=sys.stderr)
    sys.exit(1)
