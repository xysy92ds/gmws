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

## 多密钥 / 多渠道（LLMPool）

一个 key 不够用时，给多个「渠道」= 多个 (base_url, api_key, model) 三元组：

```sh
export GMWS_LLM_API_KEYS="sk-aaa,sk-bbb"
# 可选：每个 key 各自的 URL/模型（逗号对齐；缺省位置复用下面的单 key 配置）
export GMWS_LLM_BASE_URLS="https://api.openai.com/v1,https://api.deepseek.com/v1"
export GMWS_LLM_MODELS="gpt-4o-mini,deepseek-chat"
export GMWS_LLM_BASE_URL=https://api.openai.com/v1   # 缺省复用
export GMWS_LLM_MODEL=gpt-4o-mini
```

- 遇 401/403/429（key 失效/限流/欠费）自动换下一个 key 重试；网络类错误不轮转，直接报。
- 成功的 key 会被记住（游标），后续调用优先复用。
- 与 dsh-go 的「自定义渠道」同构——那边是界面加渠道，这边是环境变量加 key。
