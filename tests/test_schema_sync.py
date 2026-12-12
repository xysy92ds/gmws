"""schema 单一真相源同步校验（ADR-007）：

1. 根 schemas/gmws_tools.json 结构合法、13 工具齐全；
2. 设备侧内嵌副本（addons/gmws_mcp/gmws_tools.json）逐字节一致；
3. mock 支持的工具名集合与 schema 一致；
4. cloud/agent 的 OpenAI tools 转换函数可处理全部 schema。
"""
import json
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class TestSchemaSync(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root_schema = json.loads((ROOT / "schemas" / "gmws_tools.json").read_text())
        cls.addon_schema_file = ROOT / "device" / "mcp-addon" / "addons" / "gmws_mcp" / "gmws_tools.json"
        cls.addon_schema = json.loads(cls.addon_schema_file.read_text())

    def test_root_schema_shape(self):
        tools = self.root_schema["tools"]
        self.assertEqual(len(tools), 16)
        names = [t["name"] for t in tools]
        self.assertEqual(len(set(names)), 16)
        for t in tools:
            self.assertIn("description", t)
            self.assertEqual(t["inputSchema"]["type"], "object")

    def test_addon_copy_is_byte_identical(self):
        root_bytes = (ROOT / "schemas" / "gmws_tools.json").read_bytes()
        self.assertEqual(root_bytes, self.addon_schema_file.read_bytes())

    def test_mock_tool_names_match_schema(self):
        from tests.mock_editor import TOOLS

        self.assertEqual({t["name"] for t in TOOLS}, {t["name"] for t in self.root_schema["tools"]})

    def test_openai_tools_conversion(self):
        from gmws_agent.llm import to_openai_tools

        conv = to_openai_tools(self.root_schema["tools"])
        self.assertEqual(len(conv), 16)
        for c in conv:
            self.assertEqual(c["type"], "function")
            self.assertIn("name", c["function"])
            self.assertEqual(c["function"]["parameters"]["type"], "object")

    def test_protocol_block_present(self):
        p = self.root_schema["protocol"]
        self.assertEqual(p["default_port"], 8765)
        self.assertEqual(p["mcp_methods"], ["initialize", "tools/list", "tools/call"])


if __name__ == "__main__":
    unittest.main()
