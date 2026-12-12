"""Agent 循环：LLM（function calling）× MCP 工具，迭代到最终答复或达到轮数上限。

纯标准库；LLM 与 MCP 两侧均可注入（测试用 FakeLLM / mock 编辑器，见 tests/）。
"""
from __future__ import annotations

import json
import time
from dataclasses import dataclass, field
from typing import Any, Protocol

from .llm import to_openai_tools
from .mcp_client import McpClient, ToolError
from .prompts import SYSTEM_PROMPT


class LLM(Protocol):
    def chat(self, messages: list[dict], tools: list[dict] | None, temperature: float = 0.2) -> dict:
        ...


@dataclass
class AgentResult:
    """一次任务的结果。"""

    final: str
    transcript: list[dict] = field(default_factory=list)
    tool_calls: list[dict] = field(default_factory=list)
    rounds: int = 0
    elapsed_s: float = 0.0


class AgentLoop:
    def __init__(
        self,
        mcp: McpClient,
        llm: Any,
        *,
        max_rounds: int = 20,
        verbose: bool = False,
        clock=time.perf_counter,
    ) -> None:
        self.mcp = mcp
        self.llm = llm
        self.max_rounds = max_rounds
        self.verbose = verbose
        self._clock = clock
        mcp.initialize()
        self._tools = to_openai_tools(mcp.tools())

    def run(self, task: str) -> AgentResult:
        t0 = self._clock()
        messages: list[dict] = [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": task},
        ]
        calls: list[dict] = []
        for round_no in range(1, self.max_rounds + 1):
            msg = self.llm.chat(messages, self._tools)
            tool_calls = msg.get("tool_calls") or []
            if not tool_calls:
                return AgentResult(
                    final=str(msg.get("content") or ""),
                    transcript=messages,
                    tool_calls=calls,
                    rounds=round_no,
                    elapsed_s=self._clock() - t0,
                )
            messages.append(
                {
                    "role": "assistant",
                    "content": msg.get("content") or "",
                    "tool_calls": tool_calls,
                }
            )
            for tc in tool_calls:
                fn = tc.get("function", {})
                name = fn.get("name", "")
                try:
                    args = json.loads(fn.get("arguments") or "{}")
                except json.JSONDecodeError:
                    args, text = {}, "tool call arguments 不是合法 JSON"
                if self.verbose:
                    print(f"  ⚙ {name}({json.dumps(args, ensure_ascii=False)[:120]})")
                try:
                    result = self.mcp.call_tool(name, args)
                    text = "\n".join(c.get("text", "") for c in result.get("content", []))
                except ToolError as e:
                    text = f"[工具失败] {e.text}"
                calls.append({"name": name, "args": args, "result_ok": not text.startswith("[工具失败]")})
                messages.append(
                    {"role": "tool", "tool_call_id": tc.get("id", ""), "content": text}
                )
        raise RuntimeError(f"Agent 达到 {self.max_rounds} 轮上限仍未收敛")
