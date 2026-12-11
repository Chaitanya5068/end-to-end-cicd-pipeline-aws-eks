#!/usr/bin/env python3
"""Local-only discovery of the account's existing service anomaly monitor."""
import re
import sys

import boto3
from botocore.exceptions import BotoCoreError, ClientError


def discover(session):
    account = session.client("sts").get_caller_identity()["Account"]
    client = session.client("ce", region_name="us-east-1")
    monitors = []
    token = None
    while True:
        page = client.get_anomaly_monitors(**({"NextPageToken": token} if token else {}))
        monitors.extend(m["MonitorArn"] for m in page["AnomalyMonitors"]
                        if m.get("MonitorType") == "DIMENSIONAL" and m.get("MonitorDimension") == "SERVICE")
        token = page.get("NextPageToken")
        if not token:
            break
    if len(monitors) != 1 or not re.fullmatch(rf"arn:aws:ce::{account}:anomalymonitor/[A-Za-z0-9-]+", monitors[0]):
        raise ValueError("Expected exactly one same-account AWS Services anomaly monitor")
    return monitors[0]


if __name__ == "__main__":
    try:
        print(discover(boto3.Session(region_name="us-east-1")))
    except (BotoCoreError, ClientError, ValueError, KeyError) as exc:
        print("Monitor discovery failed: " + type(exc).__name__, file=sys.stderr)
        sys.exit(1)
