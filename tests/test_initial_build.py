import importlib.util
import unittest
import urllib.error
import urllib.request
from unittest.mock import MagicMock, patch
from pathlib import Path

spec = importlib.util.spec_from_file_location("runner", Path(__file__).resolve().parents[1] / "scripts/initial-build.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

class InitialBuildTests(unittest.TestCase):
    def run_case(self, responses, marker=False, retry_failed=None, expected_posts=2):
        with patch.object(runner.pathlib, "Path") as path, patch.object(runner.urllib.request, "build_opener") as opener, patch.object(runner.json, "load", side_effect=responses), patch.object(runner.time, "sleep"):
            root = path.return_value
            root.exists.return_value = True
            root.__truediv__.return_value.exists.return_value = marker
            root.__truediv__.return_value.read_text.return_value = "test-password"
            response = opener.return_value.open.return_value.__enter__.return_value
            response.headers.get.return_value = "http://127.0.0.1:8080/queue/item/42/"
            runner.main(retry_failed)
            root.__truediv__.return_value.write_text.assert_called_once_with("7")
            posts = [call.args[0] for call in opener.return_value.open.call_args_list if call.args[0].get_method() == "POST"]
            self.assertEqual(len(posts), expected_posts)

    def test_success(self):
        self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {}, {"executable": {"number": 7}}, {"building": False, "result": "SUCCESS"}])

    def test_failure(self):
        with self.assertRaisesRegex(SystemExit, "Build failed"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {}, {"executable": {"number": 7}}, {"building": False, "result": "FAILURE"}])

    def test_duplicate(self):
        with self.assertRaisesRegex(SystemExit, "refusing duplicate"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"inQueue": True}])

    def test_resume_success_without_post(self):
        self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 7}}, {"building": False, "result": "SUCCESS"}], expected_posts=0)

    def test_resume_running_without_post(self):
        self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 7}}, {"building": True}, {"building": False, "result": "SUCCESS"}], expected_posts=0)

    def test_retry_requires_exact_build_number(self):
        with self.assertRaisesRegex(SystemExit, "does not match"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 6}}], retry_failed=5)

    def test_retry_failed(self):
        self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 6}}, {"building": False, "result": "FAILURE"}, {"lastBuild": {"number": 6}}, {"executable": {"number": 7}}, {"building": False, "result": "SUCCESS"}], retry_failed=6)

    def test_retry_running_is_refused(self):
        with self.assertRaisesRegex(SystemExit, "completed failed"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 6}}, {"building": True}], retry_failed=6)

    def test_existing_marker(self):
        with self.assertRaises(SystemExit) as result:
            self.run_case([], marker=True)
        self.assertEqual(result.exception.code, 0)

class ReadStatusTests(unittest.TestCase):
    def test_transient_http_failure_recovers(self):
        opener = MagicMock()
        response = MagicMock()
        opener.open.side_effect = [urllib.error.HTTPError(None, 503, "temporary", {}, None), response]
        with patch.object(runner.json, "load", return_value={"building": True}), patch.object(runner.time, "sleep"):
            self.assertEqual(runner.read_status(opener, urllib.request.Request("http://127.0.0.1:8080")), {"building": True})
        self.assertEqual(opener.open.call_count, 2)

    def test_permanent_http_error_not_retried(self):
        opener = MagicMock()
        opener.open.side_effect = urllib.error.HTTPError(None, 403, "denied", {}, None)
        with patch.object(runner.time, "sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                runner.read_status(opener, urllib.request.Request("http://127.0.0.1:8080"))
        self.assertEqual(opener.open.call_count, 1)

    def test_connection_retries_are_bounded(self):
        opener = MagicMock()
        opener.open.side_effect = urllib.error.URLError("offline")
        with patch.object(runner.time, "sleep"):
            with self.assertRaises(urllib.error.URLError):
                runner.read_status(opener, urllib.request.Request("http://127.0.0.1:8080"))
        self.assertEqual(opener.open.call_count, 4)


if __name__ == "__main__":
    unittest.main()
