"""Offline AWS SDK regression tests; no real credentials or AWS calls."""
import base64
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import urlsplit, parse_qs

import boto3

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("aws_sdk", ROOT / "scripts/aws-sdk.py")
sdk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sdk)


class SDKTests(unittest.TestCase):
    def invoke(self, session, *args):
        out = io.StringIO()
        with patch.object(sdk.boto3, "Session", return_value=session), \
             patch("sys.argv", ["aws-sdk.py", "--region", "us-east-1", *args]), \
             contextlib.redirect_stdout(out):
            sdk.main()
        return out.getvalue().strip()

    def test_service_anomaly_monitor(self):
        session = Mock()
        ce = session.client.return_value
        ce.get_anomaly_monitors.side_effect = [
            {"AnomalyMonitors": [{"MonitorType": "CUSTOM"}], "NextPageToken": "next"},
            {"AnomalyMonitors": [{"MonitorType": "DIMENSIONAL", "MonitorDimension": "SERVICE", "MonitorArn": "fixture-arn"}]},
        ]
        self.assertEqual(self.invoke(session, "service-anomaly-monitor"), "fixture-arn")
        ce.get_anomaly_monitors.assert_called_with(NextPageToken="next")
        ce.get_anomaly_monitors.side_effect = None
        ce.get_anomaly_monitors.return_value = {"AnomalyMonitors": []}
        with self.assertRaises(ValueError):
            self.invoke(session, "service-anomaly-monitor")

    def test_identity(self):
        session = Mock()
        session.client.return_value.get_caller_identity.return_value = {"Account": "0" * 12}
        self.assertEqual(self.invoke(session, "identity", "Account"), "0" * 12)
        session.client.assert_called_once_with("sts")

    def test_ecr_password_and_registry_validation(self):
        session = Mock()
        registry = "example.dkr.ecr.us-east-1.amazonaws.com"
        session.client.return_value.get_authorization_token.return_value = {
            "authorizationData": [{"proxyEndpoint": "https://" + registry,
                                   "authorizationToken": base64.b64encode(b"AWS:fixture-password").decode()}]}
        self.assertEqual(self.invoke(session, "ecr-password", registry), "fixture-password")
        with self.assertRaises(ValueError):
            self.invoke(session, "ecr-password", "wrong.example")

    def test_eks_token_is_signed_and_cluster_bound(self):
        session = boto3.Session(aws_access_key_id="fixture-access",
                                aws_secret_access_key="fixture-secret",
                                aws_session_token="fixture-session", region_name="us-east-1")
        result = sdk.eks_token(session, "us-east-1", "fixture-cluster")
        self.assertEqual(result["kind"], "ExecCredential")
        token = result["status"]["token"]
        self.assertTrue(token.startswith("k8s-aws-v1."))
        raw = token.split(".", 1)[1]
        url = urlsplit(base64.urlsafe_b64decode(raw + "=" * (-len(raw) % 4)).decode())
        query = parse_qs(url.query)
        self.assertEqual(url.hostname, "sts.us-east-1.amazonaws.com")
        self.assertEqual(query["Action"], ["GetCallerIdentity"])
        self.assertIn("x-k8s-aws-id", query["X-Amz-SignedHeaders"][0])
        self.assertEqual(query["X-Amz-Security-Token"], ["fixture-session"])
        self.assertIn("X-Amz-Signature", query)

    def test_kubeconfig_preserves_tls_and_rejects_public_endpoint(self):
        session = Mock()
        cluster = {"status": "ACTIVE", "arn": "fixture-cluster-arn",
                   "endpoint": "https://private.example",
                   "certificateAuthority": {"data": "fixture-ca"},
                   "resourcesVpcConfig": {"endpointPrivateAccess": True, "endpointPublicAccess": False}}
        session.client.return_value.describe_cluster.return_value = {"cluster": cluster}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "config"
            sdk.write_kubeconfig(session, "us-east-1", "fixture", path)
            config = json.loads(path.read_text())
            self.assertEqual(config["clusters"][0]["cluster"]["certificate-authority-data"], "fixture-ca")
            self.assertNotIn("insecure-skip-tls-verify", path.read_text())
            self.assertIn("eks-token", config["users"][0]["user"]["exec"]["args"])
            cluster["resourcesVpcConfig"]["endpointPublicAccess"] = True
            with self.assertRaises(ValueError):
                sdk.write_kubeconfig(session, "us-east-1", "fixture", path)

    def test_upload_and_symlink_rejection(self):
        session = Mock()
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.txt"
            path.write_text("fixture")
            self.invoke(session, "upload", str(path), "fixture-bucket", "reports/report.txt")
            session.client.return_value.upload_file.assert_called_once_with(
                str(path), "fixture-bucket", "reports/report.txt")
            link = path.with_name("link")
            link.symlink_to(path)
            with self.assertRaises(ValueError):
                self.invoke(session, "upload", str(link), "fixture-bucket", "reports/link")

    def test_load_balancer_pagination_and_vpc_filter(self):
        session = Mock()
        clients = {"elbv2": Mock(), "elb": Mock()}
        session.client.side_effect = lambda service: clients[service]
        def paginator(operation):
            p = Mock()
            if operation == "describe_load_balancers":
                p.paginate.return_value = [{"LoadBalancers": [{"VpcId": "other", "LoadBalancerArn": "other"}]},
                                            {"LoadBalancers": [{"VpcId": "vpc-fixture", "LoadBalancerArn": "lb"}]}]
            else:
                p.paginate.return_value = [{"TargetGroups": [{"VpcId": "vpc-fixture", "TargetGroupArn": "tg"}]}]
            return p
        clients["elbv2"].get_paginator.side_effect = paginator
        clients["elb"].get_paginator.return_value.paginate.return_value = [
            {"LoadBalancerDescriptions": [{"VPCId": "vpc-fixture", "LoadBalancerName": "classic"}]}]
        self.assertEqual(json.loads(self.invoke(session, "vpc-load-balancers", "vpc-fixture")),
                         ["lb", "tg", "classic"])

    def test_eks_version_field(self):
        session = Mock()
        session.client.return_value.describe_cluster.return_value = {"cluster": {"version": "1.36"}}
        self.assertEqual(self.invoke(session, "eks-field", "fixture", "version"), "1.36")

    def test_ssm_parameter(self):
        session = Mock()
        self.invoke(session, "put-parameter", "/fixture/url", "http://example.test")
        session.client.return_value.put_parameter.assert_called_once_with(
            Name="/fixture/url", Value="http://example.test", Type="String", Overwrite=True)


if __name__ == "__main__":
    unittest.main()
