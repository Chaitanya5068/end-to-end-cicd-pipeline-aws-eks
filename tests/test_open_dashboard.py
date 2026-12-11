"""Offline tests for dashboard routing and session cleanup."""
import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

SPEC = importlib.util.spec_from_file_location("dashboard", Path(__file__).resolve().parents[1] / "scripts/open-dashboard.py")
dashboard = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(dashboard)


class DashboardTest(unittest.TestCase):
    def test_service_ports_and_loopback(self):
        self.assertEqual(len({s[0] for s in dashboard.SERVICES.values()}), 5)
        for name in ("grafana", "prometheus", "alertmanager"):
            _, _, service, port, _ = dashboard.SERVICES[name]
            command = dashboard.forward_command("us-east-1", "devops-abcdef123456-eks", service, 27000, port, 600)
            self.assertIn("verify-eks-context.sh", command)
            self.assertIn("timeout --kill-after=5s 600", command)
            self.assertIn(f"27000:{port} --address 127.0.0.1", command)
            self.assertNotIn("0.0.0.0", command)

    def test_session_token_not_in_arguments(self):
        ssm = Mock()
        ssm.meta.endpoint_url = "https://ssm.us-east-1.amazonaws.com"
        response = {"SessionId": "fixture", "TokenValue": "private-marker", "StreamUrl": "wss://example.invalid"}
        request = {"Target": "fixture"}
        args, env = dashboard.session_arguments("plugin", ssm, request, response, "us-east-1")
        self.assertNotIn("private-marker", " ".join(args))
        self.assertEqual(args[1], dashboard.SESSION_ENV)
        self.assertEqual(json.loads(env[dashboard.SESSION_ENV]), response)

    def cleanup_fixture(self):
        ssm = Mock()
        ssm.get_paginator.return_value.paginate.return_value = [{"Sessions": []}]
        ssm.get_command_invocation.return_value = {"Status": "Cancelled"}
        tunnels = dashboard.Tunnels(ssm)
        tunnels.sessions = ["session"]
        tunnels.commands = [("command", "target")]
        process = Mock()
        process.poll.return_value = None
        tunnels.processes = [process]
        return ssm, tunnels, process

    def test_already_closed_session_is_not_a_warning(self):
        ssm, tunnels, process = self.cleanup_fixture()
        ssm.terminate_session.side_effect = RuntimeError()
        self.assertEqual(tunnels.close(), 0)
        process.terminate.assert_called_once()
        ssm.cancel_command.assert_called_once_with(CommandId="command", InstanceIds=["target"])
        ssm.get_command_invocation.assert_called_once_with(CommandId="command", InstanceId="target")

    def test_active_owned_session_and_command_remain_warnings(self):
        ssm, tunnels, _ = self.cleanup_fixture()
        ssm.get_paginator.return_value.paginate.return_value = [
            {"Sessions": [{"SessionId": "session"}, {"SessionId": "unrelated"}]}]
        ssm.get_command_invocation.return_value = {"Status": "InProgress"}
        with patch.object(dashboard.time, "sleep"):
            self.assertEqual(tunnels.close(), 2)
        ssm.terminate_session.assert_called_once_with(SessionId="session")

    def test_cleanup_status_query_failure_not_suppressed(self):
        ssm, tunnels, _ = self.cleanup_fixture()
        ssm.get_paginator.side_effect = RuntimeError()
        with patch.object(dashboard.time, "sleep"):
            self.assertEqual(tunnels.close(), 1)

    def test_already_terminal_command_is_not_a_warning(self):
        ssm, tunnels, _ = self.cleanup_fixture()
        ssm.cancel_command.side_effect = RuntimeError()
        ssm.get_command_invocation.return_value = {"Status": "Success"}
        self.assertEqual(tunnels.close(), 0)

    def test_invalid_state_url_rejected_before_aws(self):
        ssm = Mock()
        with patch.object(dashboard, "output", return_value="http://example.invalid"):
            with self.assertRaises(RuntimeError):
                dashboard.Tunnels(ssm).open("grafana", "plugin", "us-east-1", "cluster", {}, 300)
        ssm.start_session.assert_not_called()
        ssm.send_command.assert_not_called()


if __name__ == "__main__":
    unittest.main()
