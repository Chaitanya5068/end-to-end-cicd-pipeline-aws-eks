import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock

spec = importlib.util.spec_from_file_location(
    "notify", Path(__file__).resolve().parents[1] / "scripts/notify.py"
)
notify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notify)


class NotificationTests(unittest.TestCase):
    def setUp(self):
        self.config = {
            "aws_region": "us-east-1",
            "eks_cluster_name": "devops-abcdef123456-eks",
            "notification_topic_arn": "arn:aws:sns:us-east-1:" + "0" * 12 + ":devops-abcdef123456-pipeline",
        }
        self.env = {
            "PIPELINE_RESULT": "SUCCESS", "BUILD_NUMBER": "7",
            "GIT_SHA": "abcdef123456", "LAST_PIPELINE_STAGE": "Deployment Summary",
            "APPLICATION_URL": "demo-123.us-east-1.elb.amazonaws.com",
        }
        self.factory = Mock()

    def test_disabled_no_client(self):
        self.config["notification_topic_arn"] = ""
        self.assertFalse(notify.publish(self.config, self.env, self.factory))
        self.factory.assert_not_called()

    def test_success_message(self):
        self.assertTrue(notify.publish(self.config, self.env, self.factory))
        kwargs = self.factory.return_value.publish.call_args.kwargs
        self.assertEqual(kwargs["TopicArn"], self.config["notification_topic_arn"])
        self.assertIn("SUCCESS", kwargs["Subject"])
        self.assertIn("Build: 7", kwargs["Message"])
        self.assertIn("http://demo-123.us-east-1.elb.amazonaws.com", kwargs["Message"])

    def test_failure_categories(self):
        self.env["PIPELINE_RESULT"] = "FAILURE"
        for stage, category in [
            ("Quality Gate", "Code quality"),
            ("Trivy Security Scan", "Security scan"),
            ("Deploy and Smoke Test", "Deployment"),
        ]:
            with self.subTest(stage=stage):
                self.env["LAST_PIPELINE_STAGE"] = stage
                notify.publish(self.config, self.env, self.factory)
                kwargs = self.factory.return_value.publish.call_args.kwargs
                self.assertIn(category, kwargs["Subject"])
                self.assertIn("Application URL: Unavailable", kwargs["Message"])

    def test_wrong_topic_refused(self):
        self.config["notification_topic_arn"] += "-other"
        with self.assertRaises(ValueError):
            notify.publish(self.config, self.env, self.factory)
        self.factory.assert_not_called()

    def test_invalid_result_refused(self):
        self.env["PIPELINE_RESULT"] = "INVALID"
        with self.assertRaises(ValueError):
            notify.publish(self.config, self.env, self.factory)
        self.factory.assert_not_called()

    def test_invalid_url_not_included(self):
        self.env["APPLICATION_URL"] = "example.com"
        notify.publish(self.config, self.env, self.factory)
        self.assertIn("Application URL: Unavailable", self.factory.return_value.publish.call_args.kwargs["Message"])

    def test_sdk_failure_not_silently_successful(self):
        self.factory.return_value.publish.side_effect = RuntimeError("test")
        with self.assertRaises(RuntimeError):
            notify.publish(self.config, self.env, self.factory)
