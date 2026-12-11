import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock
from datetime import datetime, timezone
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "terraform/modules/cost-optimization"
spec = importlib.util.spec_from_file_location("cost_audit", MODULE / "cost_audit.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class CostAuditTests(unittest.TestCase):
    def test_package_matches_source(self):
        with zipfile.ZipFile(MODULE / "cost-audit.zip") as package:
            self.assertEqual(package.namelist(), ["cost_audit.py"])
            self.assertEqual(package.read("cost_audit.py"), (MODULE / "cost_audit.py").read_bytes())

    def test_daily_cost_pagination_and_precision(self):
        client = Mock()
        def page(amount, token=None):
            result = {"ResultsByTime": [{"Estimated": True, "Groups": [
                {"Keys": ["EC2"], "Metrics": {"UnblendedCost": {"Amount": amount, "Unit": "USD"}}}
            ]}]}
            if token:
                result["NextPageToken"] = token
            return result
        client.get_cost_and_usage.side_effect = [page("0.1", "next"), page("0.2")]
        report = audit.daily_cost(client, datetime(2026, 1, 2, tzinfo=timezone.utc), "0"*12)
        self.assertEqual(report["total_usd"], "0.3")
        self.assertTrue(report["estimated"])
        self.assertEqual(client.get_cost_and_usage.call_args.kwargs["NextPageToken"], "next")
        self.assertEqual(report["date_utc"], "2026-01-01")

    def test_no_billing_data_not_zero(self):
        client = Mock()
        client.get_cost_and_usage.return_value = {"ResultsByTime": []}
        report = audit.daily_cost(client, datetime.now(timezone.utc), "0"*12)
        self.assertIsNone(report["total_usd"])
        self.assertEqual(report["status"], "no_data")

    def test_resource_candidates(self):
        ec2, elb, cw = Mock(), Mock(), Mock()
        def paginator(name):
            p = Mock()
            p.paginate.return_value = {
                "describe_instances": [{"Reservations": [{"Instances": [{"InstanceId": "i-demo"}]}]}],
                "describe_volumes": [{"Volumes": [{"VolumeId": "vol-demo", "Tags": [{"Key": "Project", "Value": audit.PROJECT}]}]}],
            }[name]
            return p
        ec2.get_paginator.side_effect = paginator
        ec2.describe_addresses.return_value = {"Addresses": [
            {"AllocationId": "eipalloc-demo", "Tags": [{"Key": "Project", "Value": audit.PROJECT}]},
            {"AllocationId": "other", "Tags": []},
        ]}
        elb.get_paginator.return_value.paginate.return_value = [{"LoadBalancers": []}]
        cw.get_metric_statistics.return_value = {"Datapoints": [{"Average": 2}] * 24}
        findings = audit.inspect_resources(ec2, elb, cw, "vpc-demo", datetime.now(timezone.utc))
        self.assertEqual({x["type"] for x in findings}, {"low_cpu_candidate", "unattached_project_volume", "unassociated_project_eip"})
        cw.get_metric_statistics.return_value = {"Datapoints": []}
        findings = audit.inspect_resources(ec2, elb, cw, "vpc-demo", datetime.now(timezone.utc))
        self.assertNotIn("low_cpu_candidate", {x["type"] for x in findings})

    def test_invalid_mode(self):
        with self.assertRaises(ValueError):
            audit.handler({"mode": "delete"}, None)
