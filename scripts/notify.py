"""Publish a bounded, deployment-scoped Jenkins notification using the EC2 role."""
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

import boto3
from botocore.config import Config

CONFIG_PATH = Path("/etc/devops/deployment.json")
RESULTS = {"SUCCESS", "FAILURE", "UNSTABLE", "ABORTED", "NOT_BUILT"}


def clean(value, limit=300):
    return " ".join(str(value or "").split())[:limit] or "Unavailable"


def publish(config, env, client_factory=boto3.client):
    topic = config.get("notification_topic_arn", "")
    if not topic:
        print("Pipeline notifications disabled.")
        return False
    region = config["aws_region"]
    cluster = config["eks_cluster_name"]
    if not re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", region):
        raise ValueError("Invalid region")
    if not re.fullmatch(r"devops-[a-f0-9]{12}-eks", cluster):
        raise ValueError("Invalid cluster")
    prefix = cluster.removesuffix("-eks")
    if not re.fullmatch(
        rf"arn:aws:sns:{re.escape(region)}:[0-9]{{12}}:{re.escape(prefix)}-pipeline", topic
    ):
        raise ValueError("Unexpected notification topic")
    result = env.get("PIPELINE_RESULT", "")
    if result not in RESULTS:
        raise ValueError("Invalid pipeline result")
    stage = clean(env.get("LAST_PIPELINE_STAGE"), 100)
    category = "Pipeline"
    if result != "SUCCESS":
        if stage == "Quality Gate" or stage == "SonarQube Analysis":
            category = "Code quality"
        elif stage == "Trivy Security Scan":
            category = "Security scan"
        elif stage in {"Prepare EKS Deployment", "Deploy and Smoke Test", "Deployment Summary"}:
            category = "Deployment"
    hostname = env.get("APPLICATION_URL", "")
    url = "Unavailable"
    if result == "SUCCESS" and re.fullmatch(
        rf"[A-Za-z0-9-]+\.{re.escape(region)}\.elb\.amazonaws\.com", hostname
    ):
        url = "http://" + hostname
    message = "\n".join([
        "Project: End-to-End CI/CD Pipeline on AWS EKS",
        f"Result: {result}",
        f"Category: {category}",
        f"Job: {clean(env.get('JOB_NAME'))}",
        f"Build: {clean(env.get('BUILD_NUMBER'))}",
        f"Commit: {clean(env.get('GIT_SHA'))}",
        f"Last reached stage: {stage}",
        f"Application URL: {url}",
        f"Timestamp (UTC): {datetime.now(timezone.utc).isoformat()}",
        "Review the Jenkins console and archived reports for details.",
    ])
    client = client_factory(
        "sns", region_name=region,
        config=Config(connect_timeout=5, read_timeout=10, retries={"total_max_attempts": 2}),
    )
    client.publish(TopicArn=topic, Subject=f"DevOps pipeline: {result} ({category})", Message=message)
    print("Pipeline notification accepted by SNS (email delivery not guaranteed).")
    return True


def main():
    try:
        config = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        publish(config, os.environ)
        return 0
    except Exception as exc:
        # Do not disclose credentials, recipient addresses or raw SDK errors.
        print(f"Notification failed: {type(exc).__name__}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
