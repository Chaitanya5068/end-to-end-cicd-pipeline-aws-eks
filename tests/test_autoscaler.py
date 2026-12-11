from pathlib import Path
import unittest

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]


class AutoscalerConfigurationTests(unittest.TestCase):
    def test_default_capacity_and_no_prompt(self):
        config = terraform_section(ROOT, "autoscaler.tf")
        self.assertRegex(config, r"default\s*=\s*true")
        self.assertRegex(config, r"node_min_size\s*=\s*2")
        self.assertRegex(config, r"node_desired_size\s*=\s*2")
        self.assertIn("tonumber(terraform_data.worker_capacity.output)", config)
        self.assertIn("ignore_changes = [input]", config)
        node = (ROOT / "terraform/modules/eks/node-group.tf").read_text()
        self.assertIn("scaling_config[0].desired_size", node)

    def test_quota_checks_maximum_not_initial_capacity(self):
        preflight = terraform_section(ROOT, "preflight.tf")
        self.assertIn("min(4, local.affordable_workers)", preflight)
        self.assertIn("local.other_vcpus", preflight)
        self.assertIn("min(local.node_max_size, local.existing_workers)", preflight)
        self.assertIn("var.prepare_destroy ||", preflight)

    def test_irsa_scope_and_discovery(self):
        iam = (ROOT / "terraform/modules/cluster-autoscaler/main.tf").read_text()
        self.assertIn("system:serviceaccount:kube-system:devops-cluster-autoscaler", iam)
        self.assertIn("aws:ResourceTag/k8s.io/cluster-autoscaler/enabled", iam)
        self.assertIn("aws:ResourceTag/k8s.io/cluster-autoscaler/${var.cluster_name}", iam)
        self.assertNotIn("iam:PassRole", iam)

    def test_cleanup_before_ingress(self):
        script = (ROOT / "scripts/prepare-destroy.sh").read_text()
        self.assertLess(script.index("scale deployment/devops-cluster-autoscaler"), script.index("delete ingress"))

    def test_quota_formula_with_terraform(self):
        import json
        import os
        import subprocess
        import tempfile

        # Exercise the exact quota expressions from production HCL in isolation.
        preflight = terraform_section(ROOT, "preflight.tf")
        formula = preflight[preflight.index("  credited_vcpus ="):preflight.index("  required_vcpus =")]
        formula = formula.replace("data.aws_servicequotas_service_quota.ec2.value", "var.quota")
        formula = formula.replace("var.additional_update_vcpus", "var.reserve")
        formula = formula.replace("var.enable_cluster_autoscaler", "var.enabled")
        names = ["active_vcpus", "existing_jenkins", "existing_bootstrap",
                 "existing_workers", "jenkins_vcpus", "worker_vcpus", "node_min_size"]
        declarations = "\n".join('variable "' + n + '" { type = number }' for n in names)
        declarations += '\nvariable "quota" { type = number }\nvariable "reserve" { type = number }\nvariable "enabled" { type = bool }\n'
        locals_text = "\n".join("  " + n + " = var." + n for n in names)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "main.tf").write_text(declarations + "\nlocals {\n" + locals_text + "\n" + formula + "\n}\n" + 'output "capacity" { value = [local.affordable_workers, local.capacity_ceiling] }\n')
            env = {k: v for k, v in os.environ.items() if not k.startswith(("TF_VAR_", "TF_CLI_ARGS", "TF_LOG"))}
            env.pop("TF_DATA_DIR", None)
            env["TF_IN_AUTOMATION"] = "1"

            def tf(*args):
                result = subprocess.run(["terraform", *args], cwd=path, env=env,
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                return result.stdout

            tf("init", "-backend=false", "-input=false", "-no-color")
            scenarios = [
                # quota, unrelated usage, existing platform/worker counts, reserve, enabled, affordable, ceiling
                (8, 0, 0, 0, 0, 0, True, 2, 2),
                (10, 0, 0, 0, 0, 0, True, 3, 3),
                (12, 0, 0, 0, 0, 0, True, 4, 4),
                (20, 0, 0, 0, 0, 0, True, 8, 4),
                (12, 2, 1, 1, 2, 0, True, 3, 3),
                (12, 0, 1, 1, 4, 2, True, 3, 3),
                (8, 2, 0, 0, 0, 0, True, 1, 2),
                (12, 0, 0, 0, 0, 0, False, 4, 2),
            ]
            for quota, other, j, b, w, reserve, enabled, affordable, ceiling in scenarios:
                with self.subTest(quota=quota, other=other, workers=w, reserve=reserve, enabled=enabled):
                    values = dict(quota=quota, reserve=reserve, enabled=enabled,
                                  active_vcpus=other+2*(j+b+w), existing_jenkins=j,
                                  existing_bootstrap=b, existing_workers=w,
                                  jenkins_vcpus=2, worker_vcpus=2, node_min_size=2)
                    (path / "terraform.tfvars.json").write_text(json.dumps(values))
                    tf("plan", "-input=false", "-no-color", "-out=quota.tfplan")
                    plan = json.loads(tf("show", "-json", "quota.tfplan"))
                    self.assertEqual(plan["planned_values"]["outputs"]["capacity"]["value"], [affordable, ceiling])
