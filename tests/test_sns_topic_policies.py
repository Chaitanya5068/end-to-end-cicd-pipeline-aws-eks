from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


class TopicPolicies(unittest.TestCase):
    def test_no_wildcard_topic_actions(self):
        for module in ("cost-optimization", "disaster-recovery"):
            with self.subTest(module=module):
                text = (ROOT / "terraform/modules" / module / "main.tf").read_text()
                self.assertNotIn('"sns:*"', text)
                self.assertIn('"sns:ListSubscriptionsByTopic"', text)
                self.assertIn('"sns:Publish"', text)

    def test_topic_policy_statements_have_unique_ids(self):
        for module, expected_count in (("cost-optimization", 2), ("disaster-recovery", 2)):
            with self.subTest(module=module):
                text = (ROOT / "terraform/modules" / module / "main.tf").read_text()
                policy = text.split('resource "aws_sns_topic_policy"', 1)[1].split('\nresource "', 1)[0]
                ids = re.findall(r'^\s*Sid\s*=\s*"([A-Za-z0-9]+)"', policy, re.M)
                self.assertEqual(len(ids), expected_count)
                self.assertEqual(len(ids), len(set(ids)))
                self.assertEqual(len(ids), len(re.findall(r'^\s*Effect\s*=', policy, re.M)))
