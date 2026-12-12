"""GMWS 一行式工具调用：从 shell 直连 MCP 服务，便于调试与 dsh-go 终端内快速操作。

用法：
  PYTHONPATH=cloud/agent python3 ci/gmws_call.py --list
  PYTHONPATH=cloud/agent python3 ci/gmws_call.py editor_status
  PYTHONPATH=cloud/agent python3 ci/gmws_call.py scene_add_node --args '{"scene":"res://ball.tscn","node_name":"Ball2","node_type":"Sprite2D"}'
  [--host 127.0.0.1] [--port 8765]
"""
import argparse
import json
import sys

sys.path.insert(0, "cloud/agent")
from gmws_agent.mcp_client import McpClient, ToolError  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description="GMWS MCP 一行式调用")
    ap.add_argument("tool", nargs="?", help="工具名（--list 查看全部）")
    ap.add_argument("--args", default="{}", help="JSON 参数对象")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    try:
        c = McpClient(a.host, a.port, timeout=20)
    except OSError as e:
        print(f"✗ 连不上 {a.host}:{a.port}: {e}", file=sys.stderr)
        return 2
    try:
        if a.list or not a.tool:
            for t in c.tools():
                print("-", t["name"], "|", t.get("description", "")[:60])
            return 0
        c.initialize()
        args = json.loads(a.args)
        print(c.tool_text(a.tool, args))
        return 0
    except ToolError as e:
        print(f"✗ [{a.tool}] {e.text}", file=sys.stderr)
        return 1
    finally:
        c.close()


if __name__ == "__main__":
    raise SystemExit(main())
