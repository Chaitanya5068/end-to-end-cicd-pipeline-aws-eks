from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class SimplifiedCostTest(unittest.TestCase):
    def test_no_anomaly_dependency(self):
        for path in ROOT.rglob("*.tf"):
            if ".terraform" in path.parts:
                continue
            text = path.read_text(encoding="utf-8")
            for marker in ("aws_ce_anomaly_", "existing_anomaly_monitor_arn",
                           "existing_cost_anomaly_monitor_arn", "costalerts.amazonaws.com"):
                self.assertNotIn(marker, text, str(path))
        self.assertFalse((ROOT / "scripts/discover-anomaly-monitor.py").exists())

    def test_budget_and_audit_retained(self):
        text = (ROOT / "terraform/modules/cost-optimization/main.tf").read_text()
        for marker in ('resource "aws_budgets_budget" "spending"',
                       'toset([50, 80, 100])', 'budgets.amazonaws.com',
                       'resource "aws_sns_topic_subscription" "email"',
                       'resource "aws_lambda_function" "audit"',
                       'rate(1 hour)', 'cron(0 12 * * ? *)',
                       'ce:GetCostAndUsage', 's3:PutObject', 'sns:Publish'):
            self.assertIn(marker, text)
