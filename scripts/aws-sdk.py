#!/usr/bin/env python3
"""Small AWS SDK operations for the deployment; never log credentials."""
import argparse
import base64
import json
import os
from pathlib import Path
import sys
import tempfile
from datetime import datetime, timedelta, timezone

from botocore.signers import RequestSigner

import boto3
from botocore.exceptions import BotoCoreError, ClientError


def eks_token(session, region, cluster):
    # EKS IAM authentication uses a signed STS GetCallerIdentity URL.
    # Bind the cluster ID into the signature and use regional STS.
    sts = session.client("sts", region_name=region,
                         endpoint_url=f"https://sts.{region}.amazonaws.com")
    service_id = sts.meta.service_model.service_id
    signer = RequestSigner(service_id, region, "sts", "v4",
                           session.get_credentials(), session.events)
    url = signer.generate_presigned_url(
        {"method": "GET",
         "url": sts.meta.endpoint_url + "/?Action=GetCallerIdentity&Version=2011-06-15",
         "body": {}, "headers": {"x-k8s-aws-id": cluster}, "context": {}},
        region_name=region, expires_in=60, operation_name="")
    token = "k8s-aws-v1." + base64.urlsafe_b64encode(url.encode()).decode().rstrip("=")
    return {"apiVersion": "client.authentication.k8s.io/v1beta1",
            "kind": "ExecCredential", "status": {"token": token,
            "expirationTimestamp": (datetime.now(timezone.utc) + timedelta(minutes=14)).strftime("%Y-%m-%dT%H:%M:%SZ")}}


def write_kubeconfig(session, region, cluster_name, path):
    cluster = session.client("eks").describe_cluster(name=cluster_name)["cluster"]
    if (cluster["status"] != "ACTIVE" or not cluster["endpoint"].startswith("https://")
            or not cluster["resourcesVpcConfig"]["endpointPrivateAccess"]
            or cluster["resourcesVpcConfig"]["endpointPublicAccess"]):
        raise ValueError("Expected active private-only EKS cluster")
    name = cluster["arn"]
    config = {"apiVersion": "v1", "kind": "Config", "current-context": name,
              "clusters": [{"name": name, "cluster": {"server": cluster["endpoint"],
                            "certificate-authority-data": cluster["certificateAuthority"]["data"]}}],
              "contexts": [{"name": name, "context": {"cluster": name, "user": name}}],
              "users": [{"name": name, "user": {"exec": {
                  "apiVersion": "client.authentication.k8s.io/v1beta1",
                  "command": sys.executable,
                  "args": [str(Path(__file__).resolve()), "--region", region, "eks-token", cluster_name],
                  "interactiveMode": "Never"}}}]}
    path.parent.mkdir(parents=True, exist_ok=True)
    # JSON is valid kubeconfig YAML. Atomic replacement; no token persisted.
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as out:
        temp = Path(out.name)
        try:
            json.dump(config, out)
            out.close()
            os.chmod(temp, 0o600)
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--region", default=os.environ.get("AWS_REGION"))
    sub = parser.add_subparsers(dest="operation", required=True)
    identity = sub.add_parser("identity")
    identity.add_argument("field", choices=("Account", "Arn"))
    sub.add_parser("service-anomaly-monitor")
    upload = sub.add_parser("upload")
    upload.add_argument("source", type=Path)
    upload.add_argument("bucket")
    upload.add_argument("key")
    login = sub.add_parser("ecr-password")
    login.add_argument("registry")
    image = sub.add_parser("ecr-image")
    image.add_argument("repository")
    image.add_argument("tag")
    token = sub.add_parser("eks-token")
    token.add_argument("cluster")
    config = sub.add_parser("eks-config")
    config.add_argument("cluster")
    config.add_argument("path", type=Path)
    field = sub.add_parser("eks-field")
    field.add_argument("cluster")
    field.add_argument("field", choices=("status", "version", "endpoint", "certificateAuthority.data",
                                         "resourcesVpcConfig.vpcId", "resourcesVpcConfig.endpointPrivateAccess",
                                         "resourcesVpcConfig.endpointPublicAccess"))
    cleanup = sub.add_parser("vpc-load-balancers")
    cleanup.add_argument("vpc")
    parameter = sub.add_parser("put-parameter")
    parameter.add_argument("name")
    parameter.add_argument("value")
    args = parser.parse_args()
    if not args.region:
        parser.error("AWS region is required")
    session = boto3.Session(region_name=args.region)
    if args.operation == "identity":
        print(session.client("sts").get_caller_identity()[args.field])
    elif args.operation == "service-anomaly-monitor":
        monitors = []
        client = session.client("ce", region_name="us-east-1")
        token = None
        while True:
            page = client.get_anomaly_monitors(**({"NextPageToken": token} if token else {}))
            monitors.extend(m["MonitorArn"] for m in page["AnomalyMonitors"]
                            if m.get("MonitorType") == "DIMENSIONAL" and m.get("MonitorDimension") == "SERVICE")
            token = page.get("NextPageToken")
            if not token:
                break
        if len(monitors) != 1:
            raise ValueError("Expected exactly one existing AWS Services anomaly monitor")
        print(monitors[0])
    elif args.operation == "eks-token":
        print(json.dumps(eks_token(session, args.region, args.cluster)))
    elif args.operation == "eks-config":
        write_kubeconfig(session, args.region, args.cluster, args.path)
    elif args.operation == "eks-field":
        value = session.client("eks").describe_cluster(name=args.cluster)["cluster"]
        for key in args.field.split("."):
            value = value[key]
        print(str(value).lower() if isinstance(value, bool) else value)
    elif args.operation == "vpc-load-balancers":
        matches = []
        for service, operation, key, vpc_key, identifier in (
            ("elbv2", "describe_load_balancers", "LoadBalancers", "VpcId", "LoadBalancerArn"),
            ("elbv2", "describe_target_groups", "TargetGroups", "VpcId", "TargetGroupArn"),
            ("elb", "describe_load_balancers", "LoadBalancerDescriptions", "VPCId", "LoadBalancerName"),
        ):
            paginator = session.client(service).get_paginator(operation)
            for page in paginator.paginate():
                matches.extend(item[identifier] for item in page[key] if item.get(vpc_key) == args.vpc)
        print(json.dumps(matches))
    elif args.operation == "put-parameter":
        session.client("ssm").put_parameter(Name=args.name, Value=args.value, Type="String", Overwrite=True)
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
