"""MCP 客户端 ↔ mock 服务器：initialize / tools/list / tools/call（含 isError 语义）。"""
import unittest

from gmws_agent.mcp_client import McpClient, ToolError
from tests.mock_editor import MockGodot

SCHEMA_NAMES = [
    "editor_status", "project_new", "project_open", "file_read", "file_write",
    "scene_new", "scene_add_node", "scene_set_prop", "scene_connect_signal",
    "run_project", "stop_project", "logs_tail", "screenshot", "asset_import",
 "file_delete", "scene_remove_node",
 "scene_inspect", "file_list",
 "resource_create", "resource_set",
 "run_status", "editor_reload", "file_write_batch", "project_sync",
 "runtime_status", "runtime_screenshot", "runtime_perf", "runtime_tree",
 "runtime_get", "runtime_set", "runtime_call", "runtime_eval",
 "input_tap", "input_swipe", "input_key",
]


class TestMcpClient(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mock = MockGodot()
        cls.port = cls.mock.start()

    @classmethod
    def tearDownClass(cls):
        cls.mock.stop()

    def setUp(self):
        self.client = McpClient(port=self.port)

    def tearDown(self):
        self.client.close()

    def test_initialize(self):
        r = self.client.initialize()
        self.assertEqual(r["serverInfo"]["name"], "gmws-mcp")
        self.assertEqual(r["capabilities"]["tools"]["listChanged"], False)

    def test_tools_list_matches_schema(self):
        tools = self.client.tools()
        self.assertEqual([t["name"] for t in tools], SCHEMA_NAMES)

    def test_editor_status(self):
        text = self.client.tool_text("editor_status")
        self.assertIn("mock", text)

    def test_unknown_tool_is_mcp_error_not_rpc_error(self):
        with self.assertRaises(ToolError) as cm:
            self.client.call_tool("nope_tool")
        self.assertIn("unknown tool", cm.exception.text)

    def test_tool_missing_param_is_iserror(self):
        with self.assertRaises(ToolError) as cm:
            self.client.call_tool("file_write", {"path": ""})
        self.assertIn("缺 path", cm.exception.text)

    def test_multi_call_state_accumulates(self):
        self.client.call_tool("project_new", {"name": "demo", "title": "Demo"})
        self.client.call_tool("scene_new", {"name": "res://main.tscn", "root_type": "Node2D"})
        self.client.call_tool("run_project")
        self.assertTrue(self.mock.running)
        self.assertIn("main scene started", self.client.tool_text("logs_tail"))
        self.client.call_tool("stop_project")
        self.assertFalse(self.mock.running)


if __name__ == "__main__":
    unittest.main()
