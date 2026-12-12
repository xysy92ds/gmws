# GMWS — Godot 手机 AI 开发工作站

用户只面对一个对话界面；AI Agent 通过 [MCP](https://modelcontextprotocol.io) 结构化接口，直接操作 **Android 手机上的 Godot 4.8 编辑器**，完成 建项目 → 写 GDScript → 搭场景 → 运行调试。主线零 ADB、零虚拟机、零 PC。

```
 对话界面(dsh-go / 自研App / Web)
        │
   云端或手机内 LLM（密钥）
        │  Agent 循环（tool calling）
        ▼
   GMWS Agent ──TCP JSON-RPC(MCP 子集)──▶ GMWS MCP 插件（Godot 编辑器内）
        127.0.0.1:8765                        │ 编辑器 API：文件/场景/运行/日志/截图
                                              ▼
                              项目文件（手机存储）＋ 运行中的游戏
```

## 目录

| 路径 | 职责 |
|---|---|
| `device/editor/` | 官方 Godot Android 编辑器 + GABE 下载脚本（URL 已验证） |
| `device/mcp-addon/` | GMWS MCP 插件（GDScript，装进编辑器工程，起 TCP 服务） |
| `cloud/agent/` | Agent 循环（纯 Python 标准库；OpenAI 兼容 LLM 接口） |
| `schemas/gmws_tools.json` | **协议单一真相源**（13 个工具，CI 同步校验） |
| `tests/` | mock 编辑器 + E2E，不依赖真机，<1 分钟跑完 |
| `docs/` | PLAN / ARCHITECTURE / MCP-TOOLS / DSH-INTEGRATION / ROADMAP |
| `examples/hello-world/` | `project_new` 应产出的参考项目 |

## 快速开始

```sh
# 1) 测试（无需真机、无需 Godot）
ci/run_tests.sh

# 2) 手机上：装编辑器 + 插件（见 device/editor/README.md、device/mcp-addon/INSTALL.md）

# 3) Agent 跑全流程（手机与 agent 同机或同局域网）
export GMWS_LLM_API_KEY=... GMWS_LLM_BASE_URL=... GMWS_LLM_MODEL=...
python3 -m gmws_agent --host 127.0.0.1 --port 8765 "做一个会跳的小球游戏"
```

## 最高指示

本仓库 `AGENTS.md` 为每个会话的最高指示（250 分标准、效率 4 倍、资源不设限、工程规范、项目不变量）。

## License

MIT。Godot 引擎本身为 MIT（4.x），本仓库不重述引擎条款。
