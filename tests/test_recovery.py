import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("recovery", ROOT / "scripts/recovery.py")
recovery = importlib.util.module_from_spec(spec)
spec.loader.exec_module(recovery)


class RecoveryTests(unittest.TestCase):
    def backup(self, selections=(), jobs=(), points=()):
        client = Mock()
        client.can_paginate.return_value = True
        values = {
            "list_backup_plans": {"BackupPlansList": []},
            "list_backup_selections": {"BackupSelectionsList": list(selections)},
            "list_backup_jobs": {"BackupJobs": list(jobs)},
            "list_recovery_points_by_backup_vault": {"RecoveryPoints": list(points)},
        }
        def paginator(name):
            p = Mock()
            p.paginate.return_value = [values[name]]
            return p
        client.get_paginator.side_effect = paginator
        return client

    def test_manual_pagination(self):
        client = Mock()
        client.can_paginate.return_value = False
        client.list_backup_selections.side_effect = [
            {"BackupSelectionsList": [], "NextToken": "next"},
            {"BackupSelectionsList": [{"SelectionId": "fixture"}]}]
        pages = list(recovery.pages(client, "list_backup_selections", BackupPlanId="plan"))
        self.assertEqual(len(pages), 2)
        client.list_backup_selections.assert_called_with(BackupPlanId="plan", NextToken="next")

    def test_repeated_token_refused(self):
        client = Mock()
        client.can_paginate.return_value = False
        client.list_backup_selections.return_value = {"NextToken": "repeat"}
        with self.assertRaises(ValueError):
            list(recovery.pages(client, "list_backup_selections", BackupPlanId="plan"))

    def test_plan_absent_still_checks_vault(self):
        recovery.check_teardown(self.backup(), "devops-fixture-recovery", "volume", True, None)
        with self.assertRaises(ValueError):
            recovery.check_teardown(self.backup(points=[{}]), "devops-fixture-recovery", "volume", True, None)

    def test_plan_absent_refuses_surviving_plan(self):
        client = self.backup()
        client.get_paginator.return_value = Mock()
        p = Mock()
        p.paginate.return_value = [{"BackupPlansList": [{"BackupPlanName": "devops-fixture-daily"}]}]
        client.get_paginator.side_effect = None
        client.get_paginator.return_value = p
        with self.assertRaises(ValueError):
            recovery.check_teardown(client, "devops-fixture-recovery", "volume", True, None)

    def test_owned_empty_vault(self):
        recovery.check_teardown(self.backup(), "vault", "volume", True, "plan")

    def test_selection_active_job_and_points_block(self):
        for client in (self.backup(selections=[{}]), self.backup(jobs=[{"State": "RUNNING"}]),
                       self.backup(points=[{}]), self.backup(jobs=[{"State": "UNKNOWN"}])):
            with self.assertRaises(ValueError):
                recovery.check_teardown(client, "vault", "volume", True, "plan")

    def test_external_vault_retains_points_and_ignores_other_jobs(self):
        client = self.backup(jobs=[{"State": "RUNNING", "ResourceArn": "other"}], points=[{}])
        recovery.check_teardown(client, "vault", "volume", False, "plan")
        with self.assertRaises(ValueError):
            recovery.check_teardown(self.backup(jobs=[{"State": "RUNNING", "ResourceArn": "volume"}]),
                                    "vault", "volume", False, "plan")

    def test_state_identity(self):
        raw = json.dumps({"serial": 1, "lineage": "fixture", "outputs": {
            "expected_account_id": {"value": "0"*12}, "deployment_id": {"value": "abcdef123456"}}}).encode()
        self.assertEqual(recovery.state_identity(raw, "0"*12, "abcdef123456")["serial"], 1)
        with self.assertRaises(ValueError):
            recovery.state_identity(raw, "1"*12, "abcdef123456")

    def test_release_checksum_and_no_overwrite(self):
        account = "0"*12
        deployment = "abcdef123456"
        tag = deployment + "-1-abcdef12"
        raw = b"fixture image archive"
        manifest = {"account": account, "archive_key": f"recovery/releases/{tag}/image.tar.gz",
                    "sha256": hashlib.sha256(raw).hexdigest(), "size": len(raw),
                    "image": f"registry/devops-{deployment}-java-app:{tag}"}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "review.tar.gz"
            client = Mock()
            def responses(data):
                client.get_object.side_effect = [{"Body": io.BytesIO(json.dumps(manifest).encode())},
                                                 {"Body": io.BytesIO(data)}]
            responses(raw)
            recovery.download_release(client, "bucket", account, deployment, tag, path)
            self.assertEqual(path.read_bytes(), raw)
            responses(raw)
            with self.assertRaises(FileExistsError):
                recovery.download_release(client, "bucket", account, deployment, tag, path)
            path.unlink()
            responses(b"wrong")
            with self.assertRaises(ValueError):
                recovery.download_release(client, "bucket", account, deployment, tag, path)
            self.assertFalse(path.exists())

    def test_defaults_and_guard(self):
        root = terraform_section(ROOT, "disaster-recovery.tf")
        module = (ROOT / "terraform/modules/disaster-recovery/main.tf").read_text()
        self.assertRegex(root, r"default\s*=\s*true")
        self.assertIn("force_destroy = false", module)
        self.assertRegex(module, r"delete_after\s*=\s*7")
        self.assertIn("resources    = [local.volume_arn]", module)
        self.assertIn("var.prepare_destroy ? 0 : 1", module)
