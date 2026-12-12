"""E2E：Agent 循环（function calling）× mock 编辑器，无真机无网络。

脚本化 FakeLLM 模拟 LLM 决策序列：
editor_status → project_new → scene_new → scene_add_node → scene_set_prop
→ scene_connect_signal → file_write(缺参失败, 自纠) → file_write(成功)
→ run_project → logs_tail → stop_project → 最终汇报
"""
import json
import unittest

from gmws_agent.loop import AgentLoop
from gmws_agent.mcp_client import McpClient
from tests.mock_editor import MockGodot


class FakeLLM:
    """按脚本回 tool_calls / 最终答复；同时校验 LLM 确实收到了工具表。"""

    def __init__(self, steps: list[dict]) -> None:
        self.steps = steps
        self.i = 0
        self.saw_tools = False

    def chat(self, messages, tools, temperature=0.2):
        self.saw_tools = bool(tools)
        step = self.steps[self.i]
        self.i += 1
        if step.get("final"):
            return {"role": "assistant", "content": step["final"]}
        return {
            "role": "assistant",
            "content": "",
            "tool_calls": [
                {
                    "id": f"call-{self.i}",
                    "type": "function",
                    "function": {
                        "name": step["name"],
                        "arguments": json.dumps(step.get("args", {}), ensure_ascii=False),
                    },
                }
            ],
        }


STEPS = [
    {"name": "editor_status"},
    {"name": "project_new", "args": {"name": "bounce", "title": "Bounce"}},
    {"name": "project_open", "args": {"name": "bounce"}},
    {"name": "scene_new", "args": {"name": "res://ball.tscn", "root_type": "Node2D"}},
    {"name": "scene_add_node", "args": {"scene": "res://ball.tscn", "node_name": "Ball", "node_type": "Sprite2D"}},
    {"name": "scene_set_prop", "args": {"scene": "res://ball.tscn", "node_path": "Ball", "property": "position", "value": {"x": 100, "y": 200}}},
    {"name": "scene_connect_signal", "args": {"scene": "res://ball.tscn", "from_node": "Ball", "signal": "area_entered", "to_node": "Ball", "method": "on_hit"}},
    # 失败步：缺 path → MCP isError → LLM 自纠
    {"name": "file_write", "args": {"content": "extends Node\n"}},
    {"name": "file_write", "args": {"path": "res://main.gd", "content": "extends Node\n\nfunc _ready() -> void:\n\tprint(\"[gmws] bounce ready\")\n"}},
    {"name": "run_project"},
    {"name": "logs_tail", "args": {"lines": 10}},
    {"name": "stop_project"},
    {"final": "done：建 bounce 工程，ball.tscn 含 Ball(Sprite2D)+信号连接，main.gd 已写，运行日志正常。"},
]


class TestE2ELoop(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mock = MockGodot()
        cls.port = cls.mock.start()

    @classmethod
    def tearDownClass(cls):
        cls.mock.stop()

    def test_full_task(self):
        llm = FakeLLM(STEPS)
        with McpClient(port=self.port) as mcp:
            loop = AgentLoop(mcp, llm, verbose=False)
            result = loop.run("做一个会跳的小球游戏")

        # LLM 确实收到了 MCP 工具表
        self.assertTrue(llm.saw_tools)
        # 最终答复
        self.assertIn("done", result.final)
        self.assertEqual(len(result.tool_calls), 12)
        # mock 侧状态全部落位
        self.assertIn("bounce", self.mock.projects)
        self.assertEqual(self.mock.current, "bounce")
        ball = self.mock.scenes["res://ball.tscn"]
        self.assertEqual(ball["root"], "Node2D")
        self.assertEqual(ball["nodes"]["Ball"]["type"], "Sprite2D")
        self.assertEqual(ball["nodes"]["Ball"]["props"]["position"], {"x": 100, "y": 200})
        self.assertEqual(ball["connections"], [("Ball", "area_entered", "Ball", "on_hit")])
        self.assertIn("main.gd", self.mock.projects["bounce"])
        self.assertFalse(self.mock.running)  # 已 stop
        self.assertTrue(any("[RUN]" in l for l in self.mock.logs))
        # 失败步被正确自纠：tool_calls[7] 失败、[8] 成功
        self.assertFalse(result.tool_calls[7]["result_ok"])
        self.assertTrue(result.tool_calls[8]["result_ok"])


if __name__ == "__main__":
    unittest.main()
