import os
from pathlib import Path
import shutil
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
        shutil.copy(ROOT / "scripts/prepare-destroy.sh", self.root / "scripts")
        (self.root / "scripts/verify-eks-context.sh").write_text("exit 0\n")
        self.env = dict(os.environ, PATH=str(self.root / "bin") + ":" + os.environ["PATH"],
                        CALLS=str(self.root / "calls"), SCENARIO="success")
        self.mock("cloud-init", "exit 0")
        self.mock("sleep", "exit 0")
        (self.root / "scripts/aws-sdk.py").write_text(
            "import os,sys\n"
            "if sys.argv[1] == 'eks-field': print('vpc-123')\n"
            "elif sys.argv[1] == 'vpc-load-balancers': print('[\\"remaining\\"]' if os.environ['SCENARIO'] == 'lb_remaining' else '[]')\n"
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

    def test_remaining_load_balancer_blocks_namespace_deletion(self):
        self.assertNotEqual(self.run_script("lb_remaining").returncode, 0)
        self.assertNotIn("delete namespace", self.calls())


if __name__ == "__main__":
    unittest.main()
