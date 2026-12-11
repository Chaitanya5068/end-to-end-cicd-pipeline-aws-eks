"""Offline tests for the local two-section Terraform input workflow."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, patch
import os
import getpass
import warnings

SPEC = importlib.util.spec_from_file_location(
    "deploy", Path(__file__).resolve().parents[1] / "scripts/deploy.py")
deploy = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(deploy)


class DeployTest(unittest.TestCase):
    def test_budget(self):
        for value in ("5", "2.50", "0.01"):
            self.assertTrue(deploy.valid_budget(value))
        for value in ("0", "-1", "NaN", "Infinity", "1e5", "2.555", ""):
            self.assertFalse(deploy.valid_budget(value))

    def test_invalid_input_reprompt_and_default(self):
        with patch("builtins.input", side_effect=["wrong", ""]):
            self.assertEqual(deploy.ask("Region", lambda v: bool(deploy.REGION.fullmatch(v)),
                                        "us-east-1"), "us-east-1")

    def test_explicit_yesno_and_budget_examples(self):
        with patch("builtins.input", side_effect=["", "yes"]) as prompt:
            self.assertTrue(deploy.yesno("Enable SNS Notifications"))
            self.assertEqual(prompt.call_count, 2)
            prompt.assert_called_with("Enable SNS Notifications [yes/no]: ")
        for label, amount in (("Daily Budget USD [ex; 5]", "5"),
                              ("Monthly Budget USD [ex; 20]", "20")):
            with patch("builtins.input", side_effect=["", amount]) as prompt:
                self.assertEqual(deploy.ask(label, deploy.valid_budget), amount)
                self.assertEqual(prompt.call_count, 2)
                prompt.assert_called_with(label + ": ")

    def test_secret_does_not_fallback_to_echo(self):
        def unsafe(_):
            warnings.warn("fixture", getpass.GetPassWarning)
            return "fixture"
        with patch.object(deploy.getpass, "getpass", side_effect=unsafe):
            with self.assertRaises(getpass.GetPassWarning):
                deploy.ask("Secret", lambda v: True, secret=True)

    def test_account_and_region_validation(self):
        session = Mock()
        sts, ec2 = Mock(), Mock()
        session.client.side_effect = lambda name, **kwargs: sts if name == "sts" else ec2
        account = "123456789012"
        sts.get_caller_identity.return_value = {
            "Account": account, "Arn": "arn:aws:iam::" + account + ":user/fixture"}
        ec2.describe_regions.return_value = {"Regions": [{"RegionName": "us-east-1"}]}
        with patch.object(deploy.boto3, "Session", return_value=session):
            self.assertEqual(deploy.authenticate("us-east-1", "fixture", "fixture"), account)
            with self.assertRaises(RuntimeError):
                deploy.authenticate("us-west-2", "fixture", "fixture")
            sts.get_caller_identity.return_value["Arn"] = "arn:aws:iam::" + account + ":root"
            with self.assertRaises(RuntimeError):
                deploy.authenticate("us-east-1", "fixture", "fixture")

    def test_masked_keys_and_visible_email(self):
        access = "AK" + "IA" + "X" * 12 + "ABCD"
        secret = "S" * 40
        with patch.object(deploy, "existing_account", return_value=(None, None)), \
             patch.object(deploy, "authenticate", return_value="123456789012"), \
             patch.object(deploy.getpass, "getpass", side_effect=[access, secret]), \
             patch("builtins.input", side_effect=["", "yes", "yes", "user@example.com", "yes", "2", "20", "yes"]), \
             patch("builtins.print") as printed:
            result = deploy.collect({})
        output = str(printed.call_args_list)
        self.assertNotIn(access, output)
        self.assertNotIn(secret, output)
        self.assertIn("ABCD", output)
        self.assertIn("user@example.com", output)
        self.assertEqual(result["daily_budget_usd"], "2")
        self.assertEqual(result["expected_account_id"], "123456789012")

    def test_wrong_existing_account_refused(self):
        with patch.object(deploy, "existing_account", return_value=("123456789012", "us-east-1")), \
             patch.object(deploy, "authenticate", return_value="987654321012"), \
             patch.object(deploy.getpass, "getpass", side_effect=["AK" + "IA" + "X" * 16, "S" * 40]), \
             patch("builtins.input", return_value=""):
            with self.assertRaises(RuntimeError):
                deploy.collect({})

    def test_environment_overrides_refused(self):
        for key in ("TF_CLI_ARGS_apply", "TF_LOG", "AWS_ENDPOINT_URL_STS", "AWS_SESSION_TOKEN", "TF_WORKSPACE"):
            with patch.dict(os.environ, {key: "fixture"}, clear=True):
                with self.assertRaises(RuntimeError):
                    deploy.safe_environment()

    def test_cancel_never_invokes_terraform(self):
        with patch.object(deploy, "safe_environment", return_value={}), \
             patch.object(deploy.sys.stdin, "isatty", return_value=True), \
             patch.object(deploy, "collect", return_value=None), \
             patch.object(deploy.subprocess, "run") as runner:
            self.assertEqual(deploy.run("apply"), 0)
            runner.assert_not_called()

    def test_runtime_credentials_only_in_child_environment(self):
        inputs = {"aws_access_key": "fixture-access", "aws_secret_key": "fixture-secret",
                  "aws_region": "us-east-1"}
        runner = Mock(return_value=Mock(returncode=0))
        with patch.object(deploy, "safe_environment", return_value={}), \
             patch.object(deploy.sys.stdin, "isatty", return_value=True), \
             patch.object(deploy, "collect", return_value=inputs), \
             patch.object(deploy, "ROOT") as root, \
             patch.object(deploy.subprocess, "run", runner):
            root.__truediv__.return_value.exists.return_value = False
            root.glob.return_value = []
            self.assertEqual(deploy.run("plan"), 0)
        args, kwargs = runner.call_args
        self.assertEqual(args[0], ["terraform", "plan", "-input=false"])
        self.assertEqual(kwargs["env"]["TF_VAR_aws_secret_key"], "fixture-secret")
        self.assertEqual(kwargs["env"]["TF_VAR_prepare_destroy"], "false")
        self.assertNotIn("fixture-secret", str(args))


if __name__ == "__main__":
    unittest.main()
