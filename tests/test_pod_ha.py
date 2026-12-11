import importlib.util
from pathlib import Path
import unittest
import ast

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("ha", ROOT / "scripts/pod-ha.py")
ha = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ha)


class PodHATest(unittest.TestCase):
    def fixture(self):
        return dict(ready_nodes=["a","b"], ready_pod_nodes=["a","b"], desired=2,
            available=2, updated=2, active_pods=2, generation=1, observed_generation=1,
            spread=[dict(topologyKey="kubernetes.io/hostname", whenUnsatisfiable="DoNotSchedule", maxSkew=1, matchLabelKeys=["pod-template-hash"])],
            hpa_min=2, hpa_max=6, hpa_metrics=[{"resource":{"name":"cpu","target":{"averageUtilization":70}}}],
            hpa_status={"conditions":[{"type":"ScalingActive","status":"True"}]}, pdb_min=1, pdb_healthy=2)

    def test_balanced(self):
        self.assertTrue(all(ha.evaluate(self.fixture()).values()))

    def test_colocated(self):
        data = self.fixture()
        data["ready_pod_nodes"] = ["a","a"]
        self.assertFalse(ha.evaluate(data)["Ready replicas distributed across both nodes"])

    def test_incomplete_rollout(self):
        data = self.fixture()
        data["updated"] = 1
        self.assertFalse(ha.evaluate(data)["Rollout converged"])

    def test_missing_metrics(self):
        data = self.fixture()
        data["hpa_status"] = {}
        self.assertFalse(ha.evaluate(data)["HPA metrics active"])

    def test_revision_awareness_required(self):
        data = self.fixture()
        data["spread"][0].pop("matchLabelKeys")
        self.assertFalse(ha.evaluate(data)["Revision-aware hostname spread"])

    def test_remote_python_syntax_and_diagnostics(self):
        source = ha.REMOTE.split("python3 - <<'PY'\n", 1)[1].rsplit("\nPY", 1)[0]
        ast.parse(source)
        for field in ("node_diagnostics", "pod_diagnostics", "cpu_requested_m",
                      "memory_requested_mib", "pod-template-hash", "taints"):
            self.assertIn(field, source)

    def test_manifests(self):
        deployment = (ROOT / "kubernetes/deployment.yaml").read_text()
        self.assertIn("topologyKey: kubernetes.io/hostname\n          whenUnsatisfiable: DoNotSchedule", deployment)
        self.assertIn("nodeTaintsPolicy: Honor", deployment)
        self.assertEqual(deployment.count("matchLabelKeys:\n            - pod-template-hash"), 2)
        self.assertIn("maxUnavailable: 0", deployment)
        self.assertIn("minAvailable: 1", (ROOT / "kubernetes/pdb.yaml").read_text())
        self.assertNotIn("scripts/pod-ha.py", terraform_section(ROOT, "eks-bootstrap.tf"))
