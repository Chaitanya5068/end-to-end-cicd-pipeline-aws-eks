#!/usr/bin/env python3
"""Archive a verified release image and checksum using the Jenkins instance role."""
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

import boto3


def archive(config, env, session):
    if not config.get("enable_disaster_recovery", False):
        print("Release backups disabled.")
        return
    tag = env["IMAGE_TAG"]
    if not re.fullmatch(r"[a-f0-9]{12}-[0-9]+-[a-f0-9]{8}", tag):
        raise ValueError("Invalid immutable release tag")
    account = session.client("sts").get_caller_identity()["Account"]
    region = config["aws_region"]
    repository = config["ecr_repository_name"]
    bucket = config["logs_bucket_name"]
    if not re.fullmatch(r"devops-[a-f0-9]{12}-java-app", repository):
        raise ValueError("Unexpected repository")
    prefix = repository.removesuffix("-java-app")
    if bucket != f"{prefix}-{account}-logs":
        raise ValueError("Unexpected release archive bucket")
    image = f"{account}.dkr.ecr.{region}.amazonaws.com/{repository}:{tag}"
    if env["IMAGE_URI"] != image:
        raise ValueError("Image identity mismatch")
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if not re.fullmatch(r"[a-f0-9]{40}", commit) or not commit.startswith(tag[:12]):
        raise ValueError("Release commit mismatch")
    digest = session.client("ecr").describe_images(
        repositoryName=repository, imageIds=[{"imageTag": tag}]
    )["imageDetails"][0]["imageDigest"]
    if not re.fullmatch(r"sha256:[a-f0-9]{64}", digest):
        raise ValueError("Invalid ECR digest")
    s3 = session.client("s3")
    key = f"recovery/releases/{tag}/image.tar.gz"
    with tempfile.TemporaryDirectory(prefix="devops-release-") as directory:
        path = Path(directory) / "image.tar.gz"
        with subprocess.Popen(["docker", "image", "save", image], stdout=subprocess.PIPE) as process:
            try:
                with gzip.open(path, "wb", compresslevel=3) as stream:
                    shutil.copyfileobj(process.stdout, stream)
            except BaseException:
                process.kill()
                raise
            if process.wait() != 0:
                raise RuntimeError("Docker image export failed")
        with path.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256").hexdigest()
        s3.upload_file(str(path), bucket, key, ExtraArgs={
            "ServerSideEncryption": "AES256", "Metadata": {"sha256": checksum},
            "ExpectedBucketOwner": account,
        })
        manifest = {"schema": 1, "account": account, "region": region,
                    "commit": commit, "image": image, "ecr_digest": digest,
                    "archive_key": key, "sha256": checksum, "size": path.stat().st_size}
        s3.put_object(Bucket=bucket, Key=f"recovery/releases/{tag}/manifest.json",
                      Body=json.dumps(manifest).encode(), ContentType="application/json",
                      ServerSideEncryption="AES256", ExpectedBucketOwner=account)
    print("Verified deployment release archived; restore testing remains required.")


if __name__ == "__main__":
    with open("/etc/devops/deployment.json") as stream:
        config = json.load(stream)
    archive(config, os.environ, boto3.Session(region_name=config["aws_region"]))
