"""Render the real CloudWatch dashboard locals using a provider-free Terraform fixture."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]


class CloudWatchDashboardTest(unittest.TestCase):
    def test_dashboard_rendering(self):
        source = terraform_section(ROOT, "cloudwatch-dashboard.tf")
        source = source[source.index("locals {"):source.index('resource "aws_cloudwatch_dashboard"')]
        replacements = {
            "local.name_prefix": '"fixture"',
            "data.aws_lbs.dashboard_application.arns": "var.alb_arns",
            "module.jenkins.instance_id": '"fixture-jenkins"',
            "aws_instance.bootstrap.id": '"fixture-bootstrap"',
            "module.eks.worker_asg_name": '"fixture-asg"',
            "module.eks.cluster_name": '"fixture-eks"',
            "module.cost_optimization[0].function_name": '"fixture-audit"',
        }
        for old, new in replacements.items():
            self.assertIn(old, source)
            source = source.replace(old, new)
        source += '\noutput "body" { value = local.dashboard_body }\n'
        source += '''
variable "alb_arns" {
  type = list(string)
  default = ["arn:aws:elasticloadbalancing:us-east-1:fixture:loadbalancer/app/fixture-alb/abcdef", "arn:aws:elasticloadbalancing:us-east-1:fixture:loadbalancer/net/other/abcdef"]
}
variable "enable_cost_optimization" {
  type = bool
  default = true
}
variable "aws_region" {
  type = string
  default = "us-east-1"
}
'''
        env = {k: v for k, v in os.environ.items()
               if not k.startswith(("TF_VAR_", "TF_CLI_ARGS", "TF_LOG"))}
        env.pop("TF_DATA_DIR", None)
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / "main.tf").write_text(source)

            def tf(*args):
                result = subprocess.run(["terraform", *args], cwd=directory, env=env,
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stderr)
                return result.stdout

            tf("init", "-backend=false", "-input=false")

            def render(*flags):
                tf("plan", "-input=false", "-out=fixture.tfplan", *flags)
                plan = json.loads(tf("show", "-json", "fixture.tfplan"))
                return json.loads(plan["planned_values"]["outputs"]["body"]["value"])

            body = render()
            self.assertEqual(len(body["widgets"]), 11)
            metrics = [w["properties"]["metrics"] for w in body["widgets"] if w["type"] == "metric"]
            encoded = json.dumps(metrics)
            for value in ("fixture-jenkins", "fixture-bootstrap", "fixture-asg",
                          "app/fixture-alb/abcdef", "HealthyHostCount", "fixture-audit"):
                self.assertIn(value, encoded)
            self.assertNotIn("net/other", encoded)
            self.assertNotIn("CWAgent", encoded)
            for widget in body["widgets"]:
                self.assertLessEqual(widget["x"] + widget["width"], 24)
            empty = render("-var=enable_cost_optimization=false", "-var=alb_arns=[]")
            self.assertEqual(len(empty["widgets"]), 3)
            self.assertIn("No matching application ALB", empty["widgets"][0]["properties"]["markdown"])


if __name__ == "__main__":
    unittest.main()
