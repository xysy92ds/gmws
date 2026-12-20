# GMWS — Godot 手机 AI 开发工作站

用户只面对一个对话界面；AI Agent 通过 [MCP](https://modelcontextprotocol.io) 结构化接口，直接操作 **Android 手机上的 Godot 4.8 编辑器**，完成 建项目 → 写 GDScript → 搭场景 → 运行调试 → **游戏画面/输入注入/运行时状态/性能验收**。主线零 ADB、零虚拟机、零 PC（Godot ≥4.8 用新网络 API，≤4.7 自动回退，见 ADR-010）。

```
 对话界面(dsh-go / 自研App / Web)
        │
   云端或手机内 LLM（密钥）
        │  Agent 循环（tool calling）
        ▼
   GMWS Agent ──TCP JSON-RPC(MCP 子集)──▶ GMWS MCP 插件（Godot 编辑器内，:8765，多客户端）
        127.0.0.1:8765                        │ 编辑器 API：文件/场景/运行/日志/截图
                                              │ ⇄ 代理 → 游戏内 GMWSRuntime autoload（:8766）
                                              ▼
                    项目文件（手机存储）＋ 运行中的游戏（截图/输入/状态/性能）
```

## 两种使用形式

**① Godot 插件（给编辑器）**
- 源码：`device/mcp-addon/addons/gmws_mcp/`（5 文件，GDScript）
- 分发 zip：`bash bin/build-addon-zip.sh` → `dist/gmws_mcp-0.1.0.zip`（解压进工程根即可）
- 一键安装：`bin/gmws-install.sh <工程目录>`（复制+启用+开日志，幂等）

**② AI Skill（给 Agent）**
- 技能包：`skill/gmws/SKILL.md`（附 `reference.md`），遵循 dsh-go/agent 技能格式
- 安装到本机：`cp -r skill/gmws ~/.dsh/skills/gmws`（之后任意会话可 `skill gmws` 加载）
- 装上后 Agent 会自动知道：怎么自检（`bin/gmws-status.sh`）、怎么一行式调用（`ci/gmws_call.py`）、任务→工具序列、硬约束

## 三种调用方式

| 层 | 方式 | 示例 |
|---|---|---|
| 对话 | 直接说话（dsh-go 里的 Agent） | “给 ball.tscn 加个 Sprite2D 叫 Ball，位置 (100,200)” |
| 终端 | 现成 Agent 循环 | `python3 -m gmws_agent "做一个会跳的小球"` |
| 协议 | MCP 客户端直连 | `McpClient("127.0.0.1", 8765).call_tool("editor_status", {})` |

## 目录

| 路径 | 职责 |
|---|---|
| `device/editor/` | 官方 Godot Android 编辑器 + GABE 下载脚本（URL 已验证） |
| `device/mcp-addon/` | GMWS MCP 插件（GDScript，装进编辑器工程，起 TCP 服务） |
| `cloud/agent/` | Agent 循环（纯 Python 标准库；OpenAI 兼容 LLM 接口，支持多 key 池） |
| `schemas/gmws_tools.json` | **协议单一真相源**（35 个工具，CI 同步校验） |
| `tests/` | mock 编辑器 + E2E，不依赖真机，<1 分钟跑完 |
| `docs/` | PLAN / ARCHITECTURE / MCP-TOOLS / **RUNTIME-BRIDGE** / DSH-INTEGRATION / ROADMAP / M1-PHONE-SETUP / DEMO-RESULTS / RESEARCH-DEBUG-HOTRELOAD |
| `examples/hello-world/` | `project_new` 应产出的参考项目 |
| `ci/` | 测试、GDScript 质量门（真 Godot 4.8 headless）、M2 实机验收脚本 |

## 快速开始

```sh
# 1) 测试（无需真机、无需 Godot）
ci/run_tests.sh

# 2) GDScript 质量门（自动下载对应架构 Godot 4.8 headless）
ci/godot_check.sh

# 3) 手机上：装编辑器 + 插件 → docs/M1-PHONE-SETUP.md

# 4) M2 实机验收（运行/日志/截图，只读诊断）
PYTHONPATH=cloud/agent python3 ci/m2_accept.py

# 5) Agent 跑全流程（手机与 agent 同机或同局域网）
export GMWS_LLM_API_KEY=... GMWS_LLM_BASE_URL=... GMWS_LLM_MODEL=...
python3 -m gmws_agent --host 127.0.0.1 --port 8765 "做一个会跳的小球游戏"
```

## 最高指示

本仓库 `AGENTS.md` 为每个会话的最高指示（250 分标准、效率 4 倍、资源不设限、工程规范、项目不变量）。

## License

MIT。Godot 引擎本身为 MIT（4.x），本仓库不重述引擎条款。
