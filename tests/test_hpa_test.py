import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
def load(name, path):
    spec = importlib.util.spec_from_file_location(name, ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

remote = load("remote", "scripts/hpa-test-remote.py")
local = load("local", "scripts/hpa-test.py")


class HPATest(unittest.TestCase):
    def test_job_bounds(self):
        job = remote.job_manifest("devops-hpa-abcdef123456", 300, 20)
        self.assertEqual(job["spec"]["activeDeadlineSeconds"], 420)
        self.assertEqual(job["spec"]["backoffLimit"], 0)
        self.assertEqual(job["spec"]["ttlSecondsAfterFinished"], 120)
        pod = job["spec"]["template"]["spec"]
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertEqual(pod["containers"][0]["resources"]["limits"]["cpu"], "1000m")
        self.assertEqual(job["metadata"]["namespace"], "devops")

    def test_generator(self):
        compile(remote.GENERATOR, "generator", "exec")
        self.assertIn("HTTPConnection", remote.GENERATOR)
        self.assertIn("LOAD_COMPLETE", remote.GENERATOR)
        self.assertIn("next_slot", remote.GENERATOR)
        job = remote.job_manifest("devops-hpa-abcdef123456", 300, 20, 900)
        env = {e["name"]: e["value"] for e in job["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertEqual(env["QPS"], "900")

    def test_balanced(self):
        self.assertTrue(remote.balanced({"nodes":["a","b"],"placement":{"a":2,"b":1}}))
        self.assertFalse(remote.balanced({"nodes":["a","b"],"placement":{"a":3}}))

    def test_converged(self):
        s = dict(generation=1,observed=1,desired=3,updated=3,available=3,ready=3)
        self.assertTrue(remote.converged(s))
        s["ready"] = 2
        self.assertFalse(remote.converged(s))

    def test_context_and_bounds(self):
        ctx = ("fixture", "us-east-1", "devops-abcdef123456-eks", "fixture", "fixture")
        args = (ctx, "devops-hpa-abcdef123456", 300, 20, "abcdef123456")
        cmd = local.command(*args)
        self.assertIn("verify-eks-context.sh >/dev/null", cmd)
        self.assertIn("python3 - devops-hpa-abcdef123456 300 20 abcdef123456", cmd)
        with self.assertRaises(RuntimeError):
            local.command(ctx, args[1], 601, 20, args[4])
        with self.assertRaises(RuntimeError):
            local.command(ctx, args[1], 300, 31, args[4])

    def test_refuse_bad_baseline(self):
        with patch.object(remote, "snapshot", return_value=dict(generation=1,observed=0)), patch.object(remote, "kube") as kube:
            with self.assertRaises(RuntimeError):
                remote.run("fixture", 300, 20, "abcdef123456")
            kube.assert_not_called()
