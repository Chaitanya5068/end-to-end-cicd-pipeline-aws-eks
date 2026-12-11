#!/usr/bin/env python3
"""Explicit recovery operations: inspect, checkpoint, retrieve. Never apply or delete."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from datetime import datetime, timezone

import boto3

TERMINAL = {"COMPLETED", "FAILED", "ABORTED", "EXPIRED", "PARTIAL"}


def identity(session, account):
    if not re.fullmatch(r"[0-9]{12}", account) or session.client("sts").get_caller_identity()["Account"] != account:
        raise ValueError("AWS account mismatch")


def pages(client, operation, **kwargs):
    # Some Backup SDK operations expose NextToken without a paginator model.
    if client.can_paginate(operation):
        yield from client.get_paginator(operation).paginate(**kwargs)
        return
    seen = set()
    while True:
        page = getattr(client, operation)(**kwargs)
        yield page
        token = page.get("NextToken")
        if not token:
            return
        if token in seen:
            raise ValueError("Repeated pagination token")
        seen.add(token)
        kwargs = {**kwargs, "NextToken": token}


def check_teardown(backup, vault, volume, owned, plan_id):
    # Refuse even if an unexpected selection or running job was added manually.
    if plan_id:
        selections = list(pages(backup, "list_backup_selections", BackupPlanId=plan_id))
        if any(p["BackupSelectionsList"] for p in selections):
            raise ValueError("Backup plan still has active selections")
    else:
        # A missing state address alone does not prove the plan disappeared.
        prefix = vault.removesuffix("-recovery")
        for page in pages(backup, "list_backup_plans"):
            if any(p.get("BackupPlanName") == prefix + "-daily" for p in page["BackupPlansList"]):
                raise ValueError("Project backup plan still exists")
    if owned and not plan_id:
        try:
            backup.describe_backup_vault(BackupVaultName=vault)
        except backup.exceptions.ResourceNotFoundException:
            # Even if vault is gone, verify no active jobs for the protected volume.
            for page in pages(backup, "list_backup_jobs", ByResourceArn=volume):
                if any(j.get("State") not in TERMINAL for j in page["BackupJobs"]):
                    raise ValueError("Backup job still active")
            return
    for page in pages(backup, "list_backup_jobs", ByBackupVaultName=vault):
        for job in page["BackupJobs"]:
            if (owned or job.get("ResourceArn") == volume) and job.get("State") not in TERMINAL:
                raise ValueError("Backup job still active or state unknown")
    if owned:
        for page in pages(backup, "list_recovery_points_by_backup_vault", BackupVaultName=vault):
            if page["RecoveryPoints"]:
                raise ValueError("Owned vault has recovery points; retain or explicitly resolve before destruction")


def verify_bucket(s3, bucket, account):
    owner = {"Bucket": bucket, "ExpectedBucketOwner": account}
    s3.head_bucket(**owner)
    if s3.get_bucket_versioning(**owner).get("Status") != "Enabled":
        raise ValueError("Recovery state bucket must be versioned")
    block = s3.get_public_access_block(**owner)["PublicAccessBlockConfiguration"]
    if not all(block.get(k) is True for k in ("BlockPublicAcls", "IgnorePublicAcls", "BlockPublicPolicy", "RestrictPublicBuckets")):
        raise ValueError("Recovery state bucket must block public access")
    rules = s3.get_bucket_encryption(**owner)["ServerSideEncryptionConfiguration"]["Rules"]
    if not any(r["ApplyServerSideEncryptionByDefault"]["SSEAlgorithm"] in ("AES256", "aws:kms", "aws:kms:dsse") for r in rules):
        raise ValueError("Recovery state bucket must have encryption")


def state_identity(raw, account, deployment):
    state = json.loads(raw)
    outputs = state["outputs"]
    if outputs["expected_account_id"]["value"] != account or outputs["deployment_id"]["value"] != deployment:
        raise ValueError("State belongs to another account or deployment")
    if not state.get("lineage") or not isinstance(state.get("serial"), int):
        raise ValueError("Invalid state metadata")
    return state


def checkpoint(s3, bucket, account, deployment):
    verify_bucket(s3, bucket, account)
    # Run only with no Terraform operations in progress. State is never printed.
    result = subprocess.run(["terraform", "state", "pull"], capture_output=True, check=True, timeout=60)
    raw = result.stdout
    state = state_identity(raw, account, deployment)
    checksum = hashlib.sha256(raw).hexdigest()
    key = f"recovery/{deployment}/state/{state['serial']}-{checksum}.tfstate"
    response = s3.put_object(Bucket=bucket, Key=key, Body=raw, ExpectedBucketOwner=account,
                             ServerSideEncryption="AES256", Metadata={"sha256": checksum})
    version = response.get("VersionId")
    if not version or version == "null":
        raise ValueError("Versioned checkpoint not confirmed")
    saved = s3.get_object(Bucket=bucket, Key=key, VersionId=version, ExpectedBucketOwner=account)
    with saved["Body"] as stream:
        if hashlib.sha256(stream.read()).hexdigest() != checksum:
            raise ValueError("Checkpoint readback checksum mismatch")
    return key, version


def restore_state(s3, bucket, account, deployment, key, version, destination):
    verify_bucket(s3, bucket, account)
    if not re.fullmatch(rf"recovery/{deployment}/state/[0-9]+-[a-f0-9]{{64}}\.tfstate", key):
        raise ValueError("Unexpected checkpoint key")
    if destination.name == "terraform.tfstate" or destination.suffix != ".tfstate":
        raise ValueError("Use a new review-only .tfstate filename")
    response = s3.get_object(Bucket=bucket, Key=key, VersionId=version, ExpectedBucketOwner=account)
    with response["Body"] as stream:
        raw = stream.read()
    checksum = hashlib.sha256(raw).hexdigest()
    if response["Metadata"].get("sha256") != checksum or not key.endswith(checksum + ".tfstate"):
        raise ValueError("State checksum mismatch")
    state_identity(raw, account, deployment)
    fd = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as stream:
        stream.write(raw)


def download_release(s3, bucket, account, deployment, tag, destination):
    if not re.fullmatch(r"[a-f0-9]{12}-[0-9]+-[a-f0-9]{8}", tag):
        raise ValueError("Invalid release tag")
    manifest_key = f"recovery/releases/{tag}/manifest.json"
    response = s3.get_object(Bucket=bucket, Key=manifest_key, ExpectedBucketOwner=account)
    with response["Body"] as stream:
        manifest = json.load(stream)
    key = f"recovery/releases/{tag}/image.tar.gz"
    if (manifest.get("account") != account or manifest.get("archive_key") != key or
            not re.fullmatch(r"[a-f0-9]{64}", manifest.get("sha256", "")) or
            not manifest.get("image", "").endswith(f"/devops-{deployment}-java-app:{tag}")):
        raise ValueError("Release manifest identity mismatch")
    if not destination.name.endswith(".tar.gz"):
        raise ValueError("Use a new .tar.gz destination")
    response = s3.get_object(Bucket=bucket, Key=key, ExpectedBucketOwner=account)
    digest = hashlib.sha256()
    size = 0
    # Exclusive create: never overwrite an existing archive.
    fd = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as output, response["Body"] as stream:
            for chunk in iter(lambda: stream.read(1024*1024), b""):
                digest.update(chunk)
                size += len(chunk)
                output.write(chunk)
        if digest.hexdigest() != manifest["sha256"] or size != manifest["size"]:
            raise ValueError("Release archive checksum or size mismatch")
    except BaseException:
        destination.unlink(missing_ok=True)
        raise
    return manifest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--region", required=True)
    parser.add_argument("--account", required=True)
    parser.add_argument("--deployment", required=True)
    sub = parser.add_subparsers(dest="operation", required=True)
    guard = sub.add_parser("check-teardown")
    guard.add_argument("--vault", required=True)
    guard.add_argument("--volume", required=True)
    plan = guard.add_mutually_exclusive_group(required=True)
    plan.add_argument("--plan")
    plan.add_argument("--plan-absent", action="store_true")
    guard.add_argument("--owned", action="store_true")
    for op in ("checkpoint", "restore-state", "download-release"):
        command = sub.add_parser(op)
        command.add_argument("--bucket", required=True)
        if op == "restore-state":
            command.add_argument("--key", required=True)
            command.add_argument("--version", required=True)
        if op == "download-release":
            command.add_argument("--tag", required=True)
        if op != "checkpoint":
            command.add_argument("--destination", required=True, type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{12}", args.deployment):
        raise ValueError("Invalid deployment identity")
    session = boto3.Session(region_name=args.region)
    identity(session, args.account)
    if args.operation == "check-teardown":
        if args.owned and args.vault != f"devops-{args.deployment}-recovery":
            raise ValueError("Owned vault identity mismatch")
        if args.plan_absent and not args.owned:
            raise ValueError("Plan-absent recovery is only for an owned vault")
        check_teardown(session.client("backup"), args.vault, args.volume, args.owned, args.plan)
        print("Backup teardown check passed.")
    elif args.operation == "checkpoint":
        if args.bucket == f"devops-{args.deployment}-{args.account}-logs":
            raise ValueError("Do not checkpoint to the destructible workload archive")
        print(json.dumps(checkpoint(session.client("s3"), args.bucket, args.account, args.deployment)))
    elif args.operation == "restore-state":
        restore_state(session.client("s3"), args.bucket, args.account, args.deployment,
                      args.key, args.version, args.destination)
        print("Verified review copy created; active Terraform state unchanged.")
    else:
        manifest = download_release(session.client("s3"), args.bucket, args.account,
                                    args.deployment, args.tag, args.destination)
        print(json.dumps(manifest))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Never dump state, credentials, or request payloads.
        print("Recovery operation failed: " + type(exc).__name__, file=sys.stderr)
        sys.exit(1)
