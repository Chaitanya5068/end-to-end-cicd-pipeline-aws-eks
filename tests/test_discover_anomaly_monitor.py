import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("discover", ROOT / "scripts/discover-anomaly-monitor.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class DiscoveryTests(unittest.TestCase):
    def test_discovery(self):
        session = Mock()
        client = session.client.return_value
        account = "0" * 12
        arn = f"arn:aws:ce::{account}:anomalymonitor/fixture"
        client.get_caller_identity.return_value = {"Account": account}
        client.get_anomaly_monitors.side_effect = [
            {"AnomalyMonitors": [{"MonitorType": "CUSTOM"}], "NextPageToken": "next"},
            {"AnomalyMonitors": [{"MonitorType": "DIMENSIONAL", "MonitorDimension": "SERVICE", "MonitorArn": arn}]},
        ]
        self.assertEqual(module.discover(session), arn)
        client.get_anomaly_monitors.assert_called_with(NextPageToken="next")
        client.get_anomaly_monitors.side_effect = None
        client.get_anomaly_monitors.return_value = {"AnomalyMonitors": []}
        with self.assertRaises(ValueError):
            module.discover(session)

    def test_not_bootstrap_asset(self):
        self.assertNotIn("discover-anomaly-monitor.py", (ROOT / "eks-bootstrap.tf").read_text())
        self.assertNotIn("service-anomaly-monitor", (ROOT / "scripts/aws-sdk.py").read_text())
