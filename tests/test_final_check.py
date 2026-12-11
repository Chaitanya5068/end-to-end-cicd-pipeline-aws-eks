import importlib.util
import io
import json
from pathlib import Path
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("final_check", ROOT / "scripts/final-check.py")
final = importlib.util.module_from_spec(spec)
spec.loader.exec_module(final)


class FinalCheckTests(unittest.TestCase):
    def fixture(self):
        account, region, deployment = "0"*12, "us-east-1", "abcdef123456"
        tag = deployment+"-1-abcdef12"
        m = {"account":account,"region":region,"image":f"{account}.dkr.ecr.{region}.amazonaws.com/devops-{deployment}-java-app:{tag}",
             "archive_key":f"recovery/releases/{tag}/image.tar.gz","sha256":"a"*64,"ecr_digest":"sha256:"+"b"*64,
             "commit":deployment+"c"*28,"size":42}
        s3 = Mock()
        s3.get_object.return_value = {"Body":io.BytesIO(json.dumps(m).encode())}
        s3.head_object.return_value = {"ContentLength":42,"Metadata":{"sha256":"a"*64},"ServerSideEncryption":"AES256"}
        return s3, ("bucket",account,region,deployment,tag)

    def test_archive_metadata(self):
        client,args = self.fixture()
        self.assertEqual(final.check_archive(client,*args)["size"],42)

    def test_archive_mismatch(self):
        client,args = self.fixture()
        client.head_object.return_value["ContentLength"] = 41
        with self.assertRaises(ValueError):
            final.check_archive(client,*args)

    def test_backup_inventory_blocks_points(self):
        backup = Mock()
        backup.can_paginate.return_value = False
        backup.list_backup_selections.return_value = {"BackupSelectionsList":[{}]}
        backup.list_backup_jobs.return_value = {"BackupJobs":[]}
        backup.list_recovery_points_by_backup_vault.return_value = {"RecoveryPoints":[{}]}
        self.assertFalse(final.inventory(backup,"vault","volume","plan",True))
        backup.list_recovery_points_by_backup_vault.return_value = {"RecoveryPoints":[]}
        self.assertTrue(final.inventory(backup,"vault","volume","plan",True))
