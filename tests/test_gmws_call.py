"""ci/gmws_call.py 一行式调用工具的端到端测试（mock 编辑器 + 子进程）。"""
import os
import subprocess
import sys
import unittest

from tests.mock_editor import MockGodot

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "ci", "gmws_call.py")


class TestGmwsCall(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mock = MockGodot()
        cls.port = cls.mock.start()

    @classmethod
    def tearDownClass(cls):
        cls.mock.stop()

    def _run(self, *args):
        env = dict(os.environ, PYTHONPATH="cloud/agent")
        return subprocess.run(
            [sys.executable, SCRIPT, "--port", str(self.port), *args],
            capture_output=True, text=True, cwd=ROOT, env=env, timeout=30,
        )

    def test_list(self):
        r = self._run("--list")
        self.assertEqual(r.returncode, 0)
        for name in ("editor_status", "scene_add_node", "screenshot"):
            self.assertIn(name, r.stdout)

    def test_direct_call(self):
        r = self._run("editor_status")
        self.assertEqual(r.returncode, 0)
        self.assertIn("mock", r.stdout)

    def test_error_path(self):
        r = self._run("nope_tool")
        self.assertEqual(r.returncode, 1)
        self.assertIn("unknown tool", r.stderr)


if __name__ == "__main__":
    unittest.main()
