"""GMWS Agent 入口。

用法：
  python3 -m gmws_agent --host 127.0.0.1 --port 8765 --check        # 连通性自检
  python3 -m gmws_agent --host 127.0.0.1 --port 8765 "做一个会跳的小球游戏"
环境变量（LLM）：GMWS_LLM_BASE_URL / GMWS_LLM_API_KEY / GMWS_LLM_MODEL
"""
from __future__ import annotations

import argparse
import sys

from .llm import OpenAICompatLLM
from .loop import AgentLoop
from .mcp_client import McpClient


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="gmws_agent", description="GMWS 手机 Godot Agent")
    ap.add_argument("task", nargs="?", help="任务描述（缺省仅 --check）")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--max-rounds", type=int, default=20)
    ap.add_argument("--check", action="store_true", help="只做连通性自检（editor_status）")
    ap.add_argument("--quiet", action="store_true", help="不打印工具调用过程")
    args = ap.parse_args(argv)

    try:
        with McpClient(args.host, args.port) as mcp:
            if args.check:
                status = mcp.tool_text("editor_status")
                print(f"GMWS 连通 ✓  {status}")
                return 0
            if not args.task:
                print("缺任务：给 task 或 --check", file=sys.stderr)
                return 2
            llm = OpenAICompatLLM()
            loop = AgentLoop(mcp, llm, max_rounds=args.max_rounds, verbose=not args.quiet)
            result = loop.run(args.task)
    except Exception as e:  # noqa: BLE001 — CLI 边界统一汇报
        print(f"✗ {e}", file=sys.stderr)
        return 1
    print()
    print(result.final)
    print(f"（{result.rounds} 轮 / {len(result.tool_calls)} 次工具调用 / {result.elapsed_s:.1f}s）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
