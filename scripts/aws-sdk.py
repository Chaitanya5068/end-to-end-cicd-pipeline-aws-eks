#!/usr/bin/env python3
"""Small AWS SDK operations for the deployment; never log credentials."""
import argparse
import base64
import json
import os
from pathlib import Path
import sys

import boto3
from botocore.exceptions import BotoCoreError, ClientError


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--region", default=os.environ.get("AWS_REGION"))
    sub = parser.add_subparsers(dest="operation", required=True)
    identity = sub.add_parser("identity")
    identity.add_argument("field", choices=("Account", "Arn"))
    upload = sub.add_parser("upload")
    upload.add_argument("source", type=Path)
    upload.add_argument("bucket")
    upload.add_argument("key")
    login = sub.add_parser("ecr-password")
    login.add_argument("registry")
    image = sub.add_parser("ecr-image")
    image.add_argument("repository")
    image.add_argument("tag")
    args = parser.parse_args()
    if not args.region:
        parser.error("AWS region is required")
    session = boto3.Session(region_name=args.region)
    if args.operation == "identity":
        print(session.client("sts").get_caller_identity()[args.field])
    elif args.operation == "upload":
        if args.source.is_symlink() or not args.source.is_file():
            raise ValueError("Upload source must be a regular non-symlink file")
        session.client("s3").upload_file(str(args.source), args.bucket, args.key)
    elif args.operation == "ecr-password":
        entries = session.client("ecr").get_authorization_token()["authorizationData"]
        match = next((e for e in entries if e["proxyEndpoint"] == "https://" + args.registry), None)
        if match is None:
            raise ValueError("ECR registry mismatch")
        username, password = base64.b64decode(match["authorizationToken"], validate=True).decode().split(":", 1)
        if username != "AWS":
            raise ValueError("Unexpected ECR username")
        print(password)
    elif args.operation == "ecr-image":
        result = session.client("ecr").describe_images(repositoryName=args.repository, imageIds=[{"imageTag": args.tag}])
        print(json.dumps(result["imageDetails"], default=str))


if __name__ == "__main__":
    try:
        main()
    except (BotoCoreError, ClientError, ValueError, OSError) as exc:
        print("AWS SDK operation failed: " + type(exc).__name__, file=sys.stderr)
        sys.exit(1)
