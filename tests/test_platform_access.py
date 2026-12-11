"""Exercise the real access outputs with a provider-free Terraform fixture."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]


class PlatformAccessTest(unittest.TestCase):
    def test_access_outputs(self):
        source = terraform_section(ROOT, "platform-access.tf")
        # Substitute only external resource references; exercise real locals and outputs.
        for old, new in {
            "nonsensitive(data.aws_ssm_parameter.application_url[0].value)": '"http://app.example.invalid"',
            "module.eks.cluster_name": '"fixture-eks"',
            "module.logging.bucket_name": '"fixture-logs"',
            "aws_cloudwatch_dashboard.platform.dashboard_name": '"fixture-overview"',
        }.items():
            # Inside interpolation a quoted literal is valid HCL.
            self.assertIn(old, source)
            source = source.replace(old, new)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "access.tf").write_text(source)
            (path / "variables.tf").write_text("""
variable "prepare_destroy" { default = false }
variable "enable_disaster_recovery" { default = true }
variable "enable_notifications" { default = true }
variable "enable_cost_optimization" { default = true }
variable "aws_region" { default = "us-west-2" }
variable "repository_branch" { default = "fixture-branch" }
""")
            env = {k: v for k, v in os.environ.items()
                   if not k.startswith(("TF_VAR_", "TF_CLI_ARGS", "TF_LOG"))}
            env.pop("TF_DATA_DIR", None)
            env["TF_IN_AUTOMATION"] = "1"

            def tf(*args):
                result = subprocess.run(["terraform", *args], cwd=path, env=env,
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stderr)
                return result.stdout

            tf("init", "-backend=false", "-input=false")

            def outputs(*flags):
                tf("plan", "-input=false", "-out=fixture.tfplan", *flags)
                return json.loads(tf("show", "-json", "fixture.tfplan"))["planned_values"]["outputs"]

            active = outputs()
            self.assertEqual(active["application_health_url"]["value"], "http://app.example.invalid/api/health")
            self.assertEqual(active["grafana_dashboard_url"]["value"], "http://localhost:3000/d/devops-java-app-overview")
            for name, port in (("jenkins", 8080), ("sonarqube", 9000),
                               ("prometheus", 9090), ("alertmanager", 9093)):
                self.assertEqual(active[name + "_url"]["value"], f"http://localhost:{port}")
            self.assertIn("us-west-2", active["eks_console_url"]["value"])
            self.assertIn("fixture-eks", active["eks_console_url"]["value"])
            self.assertIn("fixture-logs", active["s3_reports_url"]["value"])
            summary = active["platform_summary"]["value"]
            self.assertIn("require authenticated tunnels", summary)
            self.assertIn("#dashboards:name=fixture-overview", summary)
            self.assertIn("Windows login passwords:", summary)
            self.assertFalse(any(v.get("sensitive") for v in active.values()))
            disabled = outputs("-var=enable_disaster_recovery=false",
                               "-var=enable_notifications=false", "-var=enable_cost_optimization=false")
            for name in ("backup_console_url", "sns_console_url"):
                self.assertIsNone(disabled.get(name, {}).get("value"))
            self.assertIn("Disabled", disabled["platform_summary"]["value"])
            teardown = outputs("-var=prepare_destroy=true")
            for name in ("platform_summary", "application_health_url", "application_version_url",
                         "application_info_url", "grafana_dashboard_url", "jenkins_url",
                         "sonarqube_url", "prometheus_url", "alertmanager_url"):
                self.assertIsNone(teardown.get(name, {}).get("value"))


if __name__ == "__main__":
    unittest.main()
