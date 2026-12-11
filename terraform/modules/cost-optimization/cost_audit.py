"""Read-only regional resource audit; account-level daily billing report."""
import json
import os
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import boto3
from botocore.config import Config

PROJECT = "end-to-end-cicd-pipeline-aws-eks"
SDK_CONFIG = Config(connect_timeout=5, read_timeout=15, retries={"total_max_attempts": 3})


def pages(client, operation, **kwargs):
    return client.get_paginator(operation).paginate(**kwargs)


def tagged(item):
    return any(t.get("Key") == "Project" and t.get("Value") == PROJECT
               for t in item.get("Tags", []))


def inspect_resources(ec2, elb, cloudwatch, vpc, now):
    findings = []
    for page in pages(ec2, "describe_instances", Filters=[
        {"Name": "vpc-id", "Values": [vpc]},
        {"Name": "instance-state-name", "Values": ["running"]},
    ]):
        for reservation in page["Reservations"]:
            for instance in reservation["Instances"]:
                iid = instance["InstanceId"]
                metrics = cloudwatch.get_metric_statistics(
                    Namespace="AWS/EC2", MetricName="CPUUtilization",
                    Dimensions=[{"Name": "InstanceId", "Value": iid}],
                    StartTime=now-timedelta(hours=24), EndTime=now,
                    Period=3600, Statistics=["Average"],
                )["Datapoints"]
                # No data or a short-lived instance is not evidence of idle capacity.
                if len(metrics) >= 20 and max(m["Average"] for m in metrics) < 5:
                    findings.append({"type": "low_cpu_candidate", "id": iid,
                                     "note": "CPU below 5% across observed hours; review workload before action"})
    for page in pages(ec2, "describe_volumes", Filters=[
        {"Name": "status", "Values": ["available"]},
        {"Name": "tag:Project", "Values": [PROJECT]},
    ]):
        for volume in page["Volumes"]:
            if tagged(volume):
                findings.append({"type": "unattached_project_volume", "id": volume["VolumeId"]})
    for address in ec2.describe_addresses(Filters=[
        {"Name": "tag:Project", "Values": [PROJECT]},
    ])["Addresses"]:
        if tagged(address) and not address.get("AssociationId") and not address.get("NetworkInterfaceId"):
            findings.append({"type": "unassociated_project_eip", "id": address["AllocationId"]})
    for page in pages(elb, "describe_load_balancers"):
        for lb in page["LoadBalancers"]:
            if lb["VpcId"] != vpc:
                continue
            arn = lb["LoadBalancerArn"]
            targets = []
            for tg_page in pages(elb, "describe_target_groups", LoadBalancerArn=arn):
                for tg in tg_page["TargetGroups"]:
                    targets.extend(elb.describe_target_health(TargetGroupArn=tg["TargetGroupArn"])["TargetHealthDescriptions"])
            if not targets:
                findings.append({"type": "load_balancer_without_targets", "id": arn,
                                 "note": "May be provisioning or intentionally empty; review only"})
    return findings


def daily_cost(ce, now, account_id):
    end = now.date()
    start = end - timedelta(days=1)
    services = {}
    token = None
    estimated = False
    periods = 0
    while True:
        params = dict(TimePeriod={"Start": str(start), "End": str(end)},
                      Granularity="DAILY", Metrics=["UnblendedCost"],
                      Filter={"Dimensions": {"Key": "LINKED_ACCOUNT", "Values": [account_id]}},
                      GroupBy=[{"Type": "DIMENSION", "Key": "SERVICE"}])
        if token:
            params["NextPageToken"] = token
        response = ce.get_cost_and_usage(**params)
        for period in response["ResultsByTime"]:
            periods += 1
            estimated |= period.get("Estimated", False)
            for group in period["Groups"]:
                metric = group["Metrics"]["UnblendedCost"]
                if metric["Unit"] != "USD":
                    raise ValueError("Unexpected billing unit")
                service = group["Keys"][0]
                services[service] = services.get(service, Decimal(0)) + Decimal(metric["Amount"])
        token = response.get("NextPageToken")
        if not token:
            break
    return {"date_utc": str(start), "scope": "current AWS account, all services and regions",
            "estimated": estimated, "status": "available" if periods else "no_data",
            "total_usd": str(sum(services.values(), Decimal(0))) if periods else None,
            "services_usd": {k: str(v) for k, v in sorted(services.items())}}


def handler(event, context):
    mode = event.get("mode")
    if mode not in {"hourly", "daily"}:
        raise ValueError("Invalid report mode")
    now = datetime.now(timezone.utc)
    region = os.environ["AUDIT_REGION"]

    def client(service, target_region=region):
        return boto3.client(service, region_name=target_region, config=SDK_CONFIG)

    report = {"timestamp_utc": now.isoformat(), "mode": mode, "region": region,
              "findings": [], "errors": [], "scope": "deployment VPC and project-tagged detached resources"}
    try:
        report["findings"] = inspect_resources(client("ec2"), client("elbv2"), client("cloudwatch"),
                                                os.environ["DEPLOYMENT_VPC"], now)
    except Exception as exc:
        report["errors"].append("resource_audit:" + type(exc).__name__)
    if mode == "daily":
        try:
            report["billing"] = daily_cost(client("ce", "us-east-1"), now, os.environ["ACCOUNT_ID"])
        except Exception as exc:
            report["errors"].append("cost_explorer:" + type(exc).__name__)
    key = "cost/" + mode + "/" + now.strftime("%Y-%m-%dT%H") + ".json"
    client("s3").put_object(Bucket=os.environ["REPORT_BUCKET"], Key=key,
                            Body=json.dumps(report, indent=2).encode(), ContentType="application/json",
                            ServerSideEncryption="AES256")
    # Hourly findings are archived, not emailed repeatedly. Daily summary includes findings.
    if mode == "daily" or report["errors"]:
        billing = report.get("billing", {})
        message = "\n".join([
            "Read-only AWS cost optimization report",
            "Mode: " + mode,
            "Prior UTC day account cost (USD): " + str(billing.get("total_usd", "Unavailable")),
            "Review candidates: " + str(len(report["findings"])),
            "Errors: " + (", ".join(report["errors"]) or "none"),
            "Report: s3://" + os.environ["REPORT_BUCKET"] + "/" + key,
            "Billing data can be delayed. No resources were stopped or deleted.",
        ])
        client("sns").publish(TopicArn=os.environ["ALERT_TOPIC"], Subject="DevOps cost audit: " + mode,
                              Message=message)
    if report["errors"]:
        raise RuntimeError("Cost audit incomplete; inspect archived report")
    return {"report_key": key, "findings": len(report["findings"])}
