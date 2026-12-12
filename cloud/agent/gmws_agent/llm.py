"""LLM 接入：OpenAI 兼容 chat/completions（纯标准库 urllib，ADR-005）。

换模型 = 换环境变量：
  GMWS_LLM_BASE_URL  如 https://api.openai.com/v1 或任意兼容网关
  GMWS_LLM_API_KEY   密钥
  GMWS_LLM_MODEL     模型名
支持 function calling（tools 参数）；不需要 function calling 的服务可传 tools=None。
"""
from __future__ import annotations

import json
import os
import urllib.error
import urllib.request
from typing import Any, Optional


class LLMError(RuntimeError):
    pass


def to_openai_tools(mcp_tools: list[dict]) -> list[dict]:
    """MCP tools（{name,description,inputSchema}）→ OpenAI functions。"""
    return [
        {
            "type": "function",
            "function": {
                "name": t["name"],
                "description": t.get("description", ""),
                "parameters": t.get("inputSchema", {"type": "object", "properties": {}}),
            },
        }
        for t in mcp_tools
    ]


class OpenAICompatLLM:
    """无状态客户端；每次 run 一个会话。"""

    def __init__(
        self,
        base_url: Optional[str] = None,
        api_key: Optional[str] = None,
        model: Optional[str] = None,
        timeout: float = 120.0,
    ) -> None:
        self.base_url = (base_url or os.environ.get("GMWS_LLM_BASE_URL", "")).rstrip("/")
        self.api_key = api_key or os.environ.get("GMWS_LLM_API_KEY", "")
        self.model = model or os.environ.get("GMWS_LLM_MODEL", "")
        self.timeout = timeout
        if not self.base_url or not self.model:
            raise LLMError("缺 GMWS_LLM_BASE_URL / GMWS_LLM_MODEL（密钥在真实调用时才需要）")

    def chat(
        self,
        messages: list[dict],
        tools: Optional[list[dict]] = None,
        temperature: float = 0.2,
    ) -> dict:
        """返回 assistant message 字典（可能带 tool_calls）。"""
        if not self.base_url or not self.model:
            raise LLMError("LLM 未配置")
        body: dict[str, Any] = {
            "model": self.model,
            "messages": messages,
            "temperature": temperature,
        }
        if tools:
            body["tools"] = tools
        req = urllib.request.Request(
            self.base_url + "/chat/completions",
            data=json.dumps(body).encode("utf-8"),
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {self.api_key}",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                data = json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            raise LLMError(f"LLM HTTP {e.code}: {e.read()[:500]!r}") from e
        except urllib.error.URLError as e:
            raise LLMError(f"LLM 网络错误: {e.reason}") from e
        try:
            return data["choices"][0]["message"]
        except (KeyError, IndexError, TypeError) as e:
            raise LLMError(f"LLM 响应格式异常: {str(data)[:300]}") from e
