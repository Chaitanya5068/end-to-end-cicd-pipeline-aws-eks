"""Offline context discovery and read-only command tests."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

from terraform_sections import terraform_section

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("eks_context", ROOT / "scripts/eks-context.py")
eks = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(eks)
ACCOUNT = "123456789012"
CLUSTER = "devops-abcdef123456-eks"
ARN = "arn:aws:eks:us-east-1:" + ACCOUNT + ":cluster/" + CLUSTER
TARGET = "i-" + "a" * 17
CONTEXT = (ACCOUNT, "us-east-1", CLUSTER, TARGET, ARN)


class ContextTest(unittest.TestCase):
    def discover(self, **overrides):
        values = dict(expected_account_id=ACCOUNT, deployment_id="abcdef123456",
                      eks_cluster_arn=ARN, eks_cluster_name=CLUSTER,
                      deployment_status="APPLICATION_READINESS_VERIFIED", bootstrap_instance_id=TARGET)
        values.update(overrides)
        with patch.dict(eks.os.environ, {}, clear=True), patch.object(
                eks, "read_tf", side_effect=lambda *a: "default" if a[0] == "workspace" else values[a[-1]]):
            return eks.discover()

    def test_discovery(self):
        self.assertEqual(self.discover(), CONTEXT)

    def test_invalid_identity(self):
        for values in ({"expected_account_id": "987654321098"}, {"eks_cluster_name": "other"},
                       {"deployment_status": "DESTROY_PREPARATION"}, {"bootstrap_instance_id": "bad"}):
            with self.subTest(values=values), self.assertRaises(RuntimeError):
                self.discover(**values)

    def test_remote_commands_fixed(self):
        for monitoring in (False, True):
            command = eks.remote_command("us-east-1", CLUSTER, monitoring)
            self.assertIn("EKS_CLUSTER=" + CLUSTER, command)
            self.assertIn("KUBECONFIG=/root/.kube/config", command)
            self.assertTrue(command.endswith("verify-monitoring.sh" if monitoring else "verify-eks-context.sh"))
        with self.assertRaises(RuntimeError):
            eks.remote_command("us-east-1", "bad; command", False)

    def fixture(self):
        session, sts, client, ssm = Mock(), Mock(), Mock(), Mock()
        session.client.side_effect = lambda name, **kw: {"sts": sts, "eks": client, "ssm": ssm}[name]
        sts.get_caller_identity.return_value = {"Account": ACCOUNT}
        client.describe_cluster.return_value = {"cluster": {"arn": ARN, "status": "ACTIVE",
            "resourcesVpcConfig": {"endpointPrivateAccess": True, "endpointPublicAccess": False}}}
        ssm.send_command.return_value = {"Command": {"CommandId": "fixture"}}
        ssm.get_command_invocation.return_value = {"Status": "Success", "ResponseCode": 0,
            "StandardOutputContent": "\n".join(("[PASS] EKS cluster ACTIVE", "[PASS] Private-only endpoint",
            "[PASS] Certificate authority verified", "[PASS] TLS server identity verified",
            "[PASS] Kubernetes API reachable"))}
        return session, sts, client, ssm

    def test_success(self):
        session, _, _, ssm = self.fixture()
        eks.verify(session, CONTEXT)
        self.assertEqual(ssm.send_command.call_args.kwargs["InstanceIds"], [TARGET])
        ssm.cancel_command.assert_not_called()

    def test_wrong_account_no_command(self):
        session, sts, _, ssm = self.fixture()
        sts.get_caller_identity.return_value = {"Account": "987654321098"}
        with self.assertRaises(RuntimeError):
            eks.verify(session, CONTEXT)
        ssm.send_command.assert_not_called()

    def test_public_endpoint_no_command(self):
        session, _, client, ssm = self.fixture()
        client.describe_cluster.return_value["cluster"]["resourcesVpcConfig"]["endpointPublicAccess"] = True
        with self.assertRaises(RuntimeError):
            eks.verify(session, CONTEXT)
        ssm.send_command.assert_not_called()

    def test_missing_evidence_fails(self):
        session, _, _, ssm = self.fixture()
        ssm.get_command_invocation.return_value["StandardOutputContent"] = ""
        with self.assertRaises(RuntimeError):
            eks.verify(session, CONTEXT)

    def test_cancel_on_interrupt(self):
        session, _, _, ssm = self.fixture()
        ssm.get_command_invocation.side_effect = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            eks.verify(session, CONTEXT)
        ssm.cancel_command.assert_called_once_with(CommandId="fixture", InstanceIds=[TARGET])

    def test_not_bootstrap_asset(self):
        self.assertNotIn("scripts/eks-context.py", terraform_section(ROOT, "eks-bootstrap.tf"))
