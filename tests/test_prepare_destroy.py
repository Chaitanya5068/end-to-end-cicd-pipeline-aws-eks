import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class DestroyPreparationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / "scripts").mkdir()
        (self.root / "bin").mkdir()
        # Use a private lock file; tests never touch host bootstrap state.
        script = (ROOT / "scripts/prepare-destroy.sh").read_text()
        script = script.replace("/run/devops-bootstrap.lock", str(self.root / "bootstrap.lock"))
        (self.root / "scripts/prepare-destroy.sh").write_text(script)
        (self.root / "scripts/verify-eks-context.sh").write_text("exit 0\n")
        self.env = dict(os.environ, PATH=str(self.root / "bin") + ":" + os.environ["PATH"],
                        CALLS=str(self.root / "calls"), SCENARIO="success")
        self.mock("cloud-init", """case "$SCENARIO" in
  historical|active|wrong_status|wait_timeout)
    if [[ "$*" == "status --wait" ]]; then
      if [[ "$SCENARIO" == wait_timeout ]]; then exit 124; fi
      exit 1
    fi
    if [[ "$SCENARIO" == wrong_status ]]; then echo 'extended_status: error - running'
    else echo 'extended_status: error - done'; fi
    exit 1 ;;
esac
exit 0""")
        self.mock("systemctl", """if [[ "$SCENARIO" == active ]]; then echo activating; else echo failed; fi""")
        self.mock("flock", """if [[ "$SCENARIO" == lock_busy ]]; then exit 1; fi; exit 0""")
        self.mock("sleep", "exit 0")
        (self.root / "scripts/aws-sdk.py").write_text(
            "import os,sys\n"
            "if sys.argv[1] == 'eks-field': print('vpc-123')\n"
            "elif sys.argv[1] == 'vpc-load-balancers': print('[\"remaining\"]' if os.environ['SCENARIO'] == 'lb_remaining' else '[]')\n"
            "else: sys.exit(1)\n"
        )
        self.mock("kubectl", """echo "$*" >> "$CALLS"
case "$*" in
  "get pv -o name")
    if [[ "$SCENARIO" == api_failure ]]; then exit 1; fi
    if [[ "$SCENARIO" == pv ]]; then echo persistentvolume/example; fi ;;
  "get ingress -A -o json")
    if [[ "$SCENARIO" == unexpected ]]; then echo '{"items":[{"metadata":{"namespace":"other","name":"other"}}]}'; else echo '{"items":[]}'; fi ;;
  "get svc -A -o json") echo '{"items":[]}' ;;
  "-n kube-system get deployment devops-cluster-autoscaler --ignore-not-found -o name")
    if [[ "$SCENARIO" == autoscaler ]]; then echo deployment.apps/devops-cluster-autoscaler; fi ;;
  "get namespace devops --ignore-not-found -o name")
    if [[ "$SCENARIO" == final_api_failure && -f "$CALLS.deleted" ]]; then exit 1; fi
    if [[ "$SCENARIO" != already_clean && ! -f "$CALLS.deleted" ]]; then echo namespace/devops; fi ;;
  "delete namespace devops --ignore-not-found=true --wait=true --timeout=600s") touch "$CALLS.deleted" ;;
esac
exit 0""")

    def mock(self, name, body):
        path = self.root / "bin" / name
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)

    def run_script(self, scenario="success", confirmed=True):
        self.env["SCENARIO"] = scenario
        args = ["--confirm", "us-east-1", "devops-abcdef123456-eks", "vpc-123"] if confirmed else []
        return subprocess.run(["bash", str(self.root / "scripts/prepare-destroy.sh"), *args],
                              env=self.env, capture_output=True, text=True, timeout=30)

    def calls(self):
        p = self.root / "calls"
        return p.read_text() if p.exists() else ""

    def test_requires_confirmation(self):
        self.assertNotEqual(self.run_script(confirmed=False).returncode, 0)
        self.assertEqual(self.calls(), "")

    def test_persistent_storage_blocks_deletion(self):
        self.assertNotEqual(self.run_script("pv").returncode, 0)
        self.assertNotIn("delete ", self.calls())

    def test_api_failure_blocks_deletion(self):
        self.assertNotEqual(self.run_script("api_failure").returncode, 0)
        self.assertNotIn("delete ", self.calls())

    def test_unexpected_ingress_blocks_deletion(self):
        self.assertNotEqual(self.run_script("unexpected").returncode, 0)
        self.assertNotIn("delete ", self.calls())

    def test_success_deletes_ingress_before_namespace(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertLess(self.calls().index("delete ingress"), self.calls().index("delete namespace devops"))

    def test_historical_cloud_init_failure_can_recover(self):
        result = self.run_script("historical")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Historical cloud-init failure", result.stdout)

    def test_active_initialization_blocks_deletion(self):
        for scenario in ("active", "wrong_status", "wait_timeout", "lock_busy"):
            with self.subTest(scenario=scenario):
                self.assertNotEqual(self.run_script(scenario).returncode, 0)
                self.assertNotIn("delete ", self.calls())

    def test_already_clean_namespace_is_safe(self):
        result = self.run_script("already_clean")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("delete ingress", self.calls())
        self.assertIn("Cluster cleanup verified", result.stdout)

    def test_final_namespace_query_failure_is_not_success(self):
        result = self.run_script("final_api_failure")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Cluster cleanup verified", result.stdout)

    def test_autoscaler_stopped_before_ingress(self):
        result = self.run_script("autoscaler")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertLess(self.calls().index("scale deployment/devops-cluster-autoscaler"),
                        self.calls().index("delete ingress"))

    def test_remaining_load_balancer_blocks_namespace_deletion(self):
        self.assertNotEqual(self.run_script("lb_remaining").returncode, 0)
        self.assertNotIn("delete namespace", self.calls())


if __name__ == "__main__":
    unittest.main()
