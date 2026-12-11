"""Test the actual interactive input declarations without AWS resources."""
from pathlib import Path
import os
import subprocess
import tempfile
import unittest

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]


class NotificationInputsTest(unittest.TestCase):
    def test_required_inputs_and_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            declarations = terraform_section(ROOT, "notifications.tf").split('module "notifications"')[0]
            (root / "main.tf").write_text(declarations + '\noutput "enabled" { value = var.enable_notifications }\n')
            env = {k: v for k, v in os.environ.items() if not k.startswith(("TF_VAR_", "TF_CLI_ARGS", "TF_LOG"))}
            env.pop("TF_DATA_DIR", None)
            env["TF_IN_AUTOMATION"] = "1"

            def tf(*args):
                return subprocess.run(["terraform", *args], cwd=root, env=env,
                                      capture_output=True, text=True, timeout=60)

            result = tf("init", "-backend=false", "-input=false")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotEqual(tf("plan", "-input=false").returncode, 0)
            for enabled, email, valid in [
                ("true", "demo@example.com", True),
                ("false", "none", True),
                ("true", "none", False),
                ("true", "invalid", False),
            ]:
                with self.subTest(enabled=enabled, email=email):
                    result = tf("plan", "-input=false", "-var=enable_notifications=" + enabled,
                                "-var=notification_email=" + email)
                    self.assertEqual(result.returncode == 0, valid, result.stderr)
