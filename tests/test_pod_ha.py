import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("ha", ROOT / "scripts/pod-ha.py")
ha = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ha)


class PodHATest(unittest.TestCase):
    def fixture(self):
        return dict(ready_nodes=["a","b"], ready_pod_nodes=["a","b"], desired=2,
            available=2, updated=2, active_pods=2, generation=1, observed_generation=1,
            spread=[dict(topologyKey="kubernetes.io/hostname", whenUnsatisfiable="DoNotSchedule", maxSkew=1)],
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

    def test_manifests(self):
        deployment = (ROOT / "kubernetes/deployment.yaml").read_text()
        self.assertIn("topologyKey: kubernetes.io/hostname\n          whenUnsatisfiable: DoNotSchedule", deployment)
        self.assertIn("nodeTaintsPolicy: Honor", deployment)
        self.assertIn("maxUnavailable: 0", deployment)
        self.assertIn("minAvailable: 1", (ROOT / "kubernetes/pdb.yaml").read_text())
        self.assertNotIn("scripts/pod-ha.py", (ROOT / "eks-bootstrap.tf").read_text())
