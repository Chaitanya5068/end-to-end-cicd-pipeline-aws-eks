"""Test real remote OpenSSL encryption and local decryption without AWS."""
import base64
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
from unittest.mock import Mock, patch

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa

SPEC = importlib.util.spec_from_file_location(
    "dashboard_credentials", Path(__file__).resolve().parents[1] / "scripts/dashboard_credentials.py")
credentials = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(credentials)


class CredentialTest(unittest.TestCase):
    def test_real_openssl_roundtrip(self):
        key = rsa.generate_private_key(public_exponent=65537, key_size=3072)
        public = key.public_key().public_bytes(
            serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture"
            marker = b"fixture-not-a-real-password"
            path.write_bytes(marker)
            command = credentials.encrypted_command("jenkins", public, "us-east-1", "fixture")
            self.assertNotIn(marker.decode(), command)
            command = command.replace("/etc/devops/secrets/admin", str(path))
            result = subprocess.run(["bash", "-c", command], capture_output=True, check=True, timeout=30)
            self.assertNotIn(marker, result.stdout + result.stderr)
            self.assertEqual(result.stderr, b"")
            ciphertext = base64.b64decode(result.stdout.strip(), validate=True)
            self.assertEqual(key.decrypt(ciphertext, padding.OAEP(
                mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None)), marker)

    def test_grafana_context_and_sources(self):
        command = credentials.encrypted_command("grafana", b"public", "us-east-1", "fixture")
        self.assertIn("verify-eks-context.sh >/dev/null 2>&1", command)
        self.assertIn("devops-grafana-admin", command)
        self.assertIn("stderr=subprocess.DEVNULL", command)
        with self.assertRaises(ValueError):
            credentials.encrypted_command("prometheus", b"public", "us-east-1", "fixture")

    def test_ssm_ciphertext_only_and_no_output_archiving(self):
        ssm = Mock()
        ssm.send_command.return_value = {"Command": {"CommandId": "fixture"}}
        marker = b"fixture-not-a-real-password"

        def command(name, public, region, cluster):
            key = serialization.load_der_public_key(public)
            ciphertext = key.encrypt(marker, padding.OAEP(
                mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None))
            ssm.get_command_invocation.return_value = {
                "Status": "Success", "ResponseCode": 0,
                "StandardOutputContent": base64.b64encode(ciphertext).decode()}
            return "public-key encryption command"

        with patch.object(credentials, "encrypted_command", side_effect=command):
            result = credentials.retrieve(ssm, "jenkins", "us-east-1", "fixture",
                                          {"jenkins": "fixture-instance"}, time.monotonic() + 10)
        self.assertEqual(result, marker.decode())
        kwargs = ssm.send_command.call_args.kwargs
        self.assertEqual(kwargs["CloudWatchOutputConfig"], {"CloudWatchOutputEnabled": False})
        self.assertNotIn("OutputS3BucketName", kwargs)
        self.assertNotIn(marker.decode(), str(kwargs))
        ssm.cancel_command.assert_not_called()

    def test_invalid_ciphertext_rejected(self):
        ssm = Mock()
        ssm.send_command.return_value = {"Command": {"CommandId": "fixture"}}
        ssm.get_command_invocation.return_value = {
            "Status": "Success", "ResponseCode": 0, "StandardOutputContent": "not encrypted"}
        with self.assertRaises(Exception):
            credentials.retrieve(ssm, "jenkins", "us-east-1", "fixture",
                                 {"jenkins": "fixture-instance"}, time.monotonic() + 10)

    def test_clipboard_clear_preserves_newer_content(self):
        clipboard = credentials.WindowsClipboard.__new__(credentials.WindowsClipboard)
        clipboard.user = Mock()
        clipboard.hwnd = 1
        clipboard.sequence = 123
        clipboard.expires = 0
        clipboard.user.GetClipboardSequenceNumber.return_value = 124
        clipboard.clear()
        clipboard.user.EmptyClipboard.assert_not_called()
        clipboard.sequence = 124
        clipboard.clear()
        clipboard.user.EmptyClipboard.assert_called_once()

    def test_clipboard_privacy_flags_before_text(self):
        clipboard = credentials.WindowsClipboard.__new__(credentials.WindowsClipboard)
        clipboard.user = Mock()
        clipboard.hwnd = 1
        clipboard.user.RegisterClipboardFormatW.side_effect = [100, 101, 102]
        clipboard._set = Mock()
        clipboard.copy("fixture")
        self.assertEqual([call.args[0] for call in clipboard._set.call_args_list], [100, 101, 102, 13])


if __name__ == "__main__":
    unittest.main()
