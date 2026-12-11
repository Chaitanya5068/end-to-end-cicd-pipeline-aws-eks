from pathlib import Path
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
