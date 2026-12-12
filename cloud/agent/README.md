# GMWS Agent（云侧 / 载体 B）

纯 Python 标准库（零依赖），把「自然语言任务 → GMWS MCP 工具调用序列 → 汇报」跑完。

```sh
cd cloud/agent
export GMWS_LLM_BASE_URL=https://api.openai.com/v1   # 或任意 OpenAI 兼容网关
export GMWS_LLM_API_KEY=sk-...
export GMWS_LLM_MODEL=gpt-4o-mini

python3 -m gmws_agent --check                    # 连通性自检
python3 -m gmws_agent "做一个会跳的小球游戏"       # 全流程
```

- 同机（dsh-go 本机引擎/终端）：`--host 127.0.0.1`；PC 侧：`--host <手机局域网IP>`。
- 工具失败不会中断：按 MCP 语义转成工具结果回喂 LLM 自纠（最多 3 次重试的约定在 system prompt）。
- 载体 A（dsh-go）见 `docs/DSH-INTEGRATION.md`；本协议与载体无关（ADR-006）。
