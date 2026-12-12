"""gmws_agent：GMWS 云侧 Agent（纯 Python 标准库）。

模块：
- mcp_client  GMWS MCP 客户端（TCP + 长度前缀 JSON-RPC2.0）
- llm         OpenAI 兼容 LLM 客户端（urllib）
- loop        Agent 循环（function calling × MCP）
- prompts     system prompt
- main        CLI 入口（python3 -m gmws_agent）
"""

__version__ = "0.1.0"
