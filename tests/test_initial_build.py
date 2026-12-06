import importlib.util
import unittest
from unittest.mock import MagicMock, patch
from pathlib import Path

spec = importlib.util.spec_from_file_location("runner", Path(__file__).resolve().parents[1] / "scripts/initial-build.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

class InitialBuildTests(unittest.TestCase):
    def run_case(self, responses, marker=False):
        with patch.object(runner.pathlib, "Path") as path, patch.object(runner.urllib.request, "build_opener") as opener, patch.object(runner.json, "load", side_effect=responses), patch.object(runner.time, "sleep"):
            root = path.return_value
            root.exists.return_value = True
            root.__truediv__.return_value.exists.return_value = marker
            root.__truediv__.return_value.read_text.return_value = "test-password"
            response = opener.return_value.open.return_value.__enter__.return_value
            response.headers.get.return_value = "http://127.0.0.1:8080/queue/item/42/"
            runner.main()
            root.__truediv__.return_value.write_text.assert_called_once_with("7")

    def test_success(self):
        self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {}, {"executable": {"number": 7}}, {"building": False, "result": "SUCCESS"}])

    def test_failure(self):
        with self.assertRaisesRegex(SystemExit, "Build failed"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {}, {"executable": {"number": 7}}, {"building": False, "result": "FAILURE"}])

    def test_duplicate(self):
        with self.assertRaisesRegex(SystemExit, "refusing duplicate"):
            self.run_case([{"crumbRequestField": "Jenkins-Crumb", "crumb": "test"}, {"lastBuild": {"number": 1}}])

    def test_existing_marker(self):
        with self.assertRaises(SystemExit) as result:
            self.run_case([], marker=True)
        self.assertEqual(result.exception.code, 0)

if __name__ == "__main__":
    unittest.main()
