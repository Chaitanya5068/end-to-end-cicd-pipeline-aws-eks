"""Exercise actual root credential variables using Terraform's built-in provider only."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[1]


class EphemeralInputsTest(unittest.TestCase):
    def test_credentials_are_runtime_only(self):
        # The fixture copies the real variable declarations, not substitutes.
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "variables.tf").write_text((ROOT / "variables.tf").read_text())
            (path / "main.tf").write_text(r"""
resource "terraform_data" "probe" {
  input = var.enable_infrastructure
  provisioner "local-exec" {
    command = "test -n \"$ACCESS\" && test -n \"$SECRET\""
    environment = {
      ACCESS = var.aws_access_key
      SECRET = var.aws_secret_key
    }
  }
}
""")
            env = {k: v for k, v in os.environ.items() if not k.startswith(("TF_VAR_", "TF_CLI_ARGS", "TF_LOG"))}
            env.pop("TF_DATA_DIR", None)
            env.update(TF_IN_AUTOMATION="1",
                       TF_VAR_expected_account_id="0" * 12,
                       TF_VAR_enable_infrastructure="true",
                       TF_VAR_aws_access_key="fixture-access-marker",
                       TF_VAR_aws_secret_key="fixture-secret-marker")

            def tf(*args):
                result = subprocess.run(["terraform", *args], cwd=path, env=env,
                                        text=True, capture_output=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                return result.stdout

            tf("init", "-backend=false", "-input=false")
            tf("plan", "-input=false", "-out=probe.tfplan")
            plan = json.loads(tf("show", "-json", "probe.tfplan"))
            for key in ("aws_access_key", "aws_secret_key"):
                self.assertNotIn(key, plan.get("variables", {}))
            with zipfile.ZipFile(path / "probe.tfplan") as archive:
                for name in archive.namelist():
                    for marker in (b"fixture-access-marker", b"fixture-secret-marker"):
                        self.assertNotIn(marker, archive.read(name))
            # Applying a saved plan requires runtime credentials again.
            env["TF_VAR_aws_access_key"] = "fixture-apply-access"
            env["TF_VAR_aws_secret_key"] = "fixture-apply-secret"
            tf("apply", "-input=false", "probe.tfplan")
            state = (path / "terraform.tfstate").read_text()
            for marker in ("fixture-access-marker", "fixture-secret-marker",
                           "fixture-apply-access", "fixture-apply-secret"):
                self.assertNotIn(marker, state)


if __name__ == "__main__":
    unittest.main()
