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
    """无状态客户端；每个 (base_url, api_key, model) 一个实例。"""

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


def _is_auth_or_rate_limit(error_text: str) -> bool:
    """401/403/429 类错误值得换 key 重试；其他（超时/格式）换了也一样。"""
    return any(code in error_text for code in ("HTTP 401", "HTTP 403", "HTTP 429", "401", "403", "429"))


class LLMPool:
    """多密钥/多渠道 LLM：每个 entry 是一个 (base_url, api_key, model) 三元组。

    - 正常：从上次成功的 key 继续（游标），避免无谓换 key
    - 401/403/429：本会话内换下一个 key 重试（最多遍历全部一次）
    - 其他错误：直接抛给调用方（Agent 循环自己消化）

    与 dsh-go 的「自定义渠道」同构：一个渠道=一个 base_url+key+模型列表。
    """

    def __init__(self, entries: list[dict], factory=None) -> None:
        if not entries:
            raise LLMError("LLMPool 需要至少一个 (base_url, api_key, model)")
        for e in entries:
            if not e.get("base_url") or not e.get("model"):
                raise LLMError("LLMPool entry 缺 base_url/model: %s" % e)
        self.entries = entries
        self._factory = factory or OpenAICompatLLM
        self._cursor = 0
        self._failures: list[str] = []

    @property
    def active_entry(self) -> dict:
        return self.entries[self._cursor]

    def chat(self, messages: list[dict], tools: Optional[list[dict]] = None, temperature: float = 0.2) -> dict:
        n = len(self.entries)
        last: Optional[LLMError] = None
        for attempt in range(n):
            i = (self._cursor + attempt) % n
            llm = self._factory(**{k: self.entries[i][k] for k in ("base_url", "api_key", "model") if k in self.entries[i]})
            try:
                out = llm.chat(messages, tools, temperature)
                self._cursor = i  # 记住可用的 key
                return out
            except LLMError as e:
                last = e
                if _is_auth_or_rate_limit(str(e)) and attempt < n - 1:
                    continue
                raise
        assert last is not None
        raise last


def make_llm_from_env() -> "OpenAICompatLLM | LLMPool":
    """按环境变量装配 LLM（单 key → OpenAICompatLLM；多 key → LLMPool）。

    单 key：GMWS_LLM_API_KEY / GMWS_LLM_BASE_URL / GMWS_LLM_MODEL
    多 key：GMWS_LLM_API_KEYS=k1,k2,...  可选 GMWS_LLM_BASE_URLS / GMWS_LLM_MODELS
            （逗号分隔、长度与 keys 相同；缺省时其余位置复用单 key 的 URL/模型）
    """
    keys = [k.strip() for k in os.environ.get("GMWS_LLM_API_KEYS", "").split(",") if k.strip()]
    if not keys:
        return OpenAICompatLLM()  # 走单 key 路径（缺配置时报错提示）
    base_urls = [u.strip() for u in os.environ.get("GMWS_LLM_BASE_URLS", "").split(",") if u.strip()]
    models = [m.strip() for m in os.environ.get("GMWS_LLM_MODELS", "").split(",") if m.strip()]
    default_url = os.environ.get("GMWS_LLM_BASE_URL", "")
    default_model = os.environ.get("GMWS_LLM_MODEL", "")
    entries = []
    for idx, key in enumerate(keys):
        url = base_urls[idx] if idx < len(base_urls) else default_url
        model = models[idx] if idx < len(models) else default_model
        entries.append({"base_url": url, "api_key": key, "model": model})
    return LLMPool(entries)

