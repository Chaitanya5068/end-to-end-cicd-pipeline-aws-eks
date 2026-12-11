from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class AutoscalerConfigurationTests(unittest.TestCase):
    def test_default_capacity_and_no_prompt(self):
        config = (ROOT / "autoscaler.tf").read_text()
        self.assertRegex(config, r"default\s*=\s*true")
        self.assertRegex(config, r"node_min_size\s*=\s*2")
        self.assertRegex(config, r"node_desired_size\s*=\s*2")
        self.assertRegex(config, r"node_max_size\s*=\s*var.enable_cluster_autoscaler \? 4 : 2")
        node = (ROOT / "terraform/modules/eks/node-group.tf").read_text()
        self.assertIn("scaling_config[0].desired_size", node)

    def test_quota_checks_maximum_not_initial_capacity(self):
        preflight = (ROOT / "preflight.tf").read_text()
        self.assertIn("(1 + local.node_max_size)", preflight)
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
