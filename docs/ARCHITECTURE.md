# 架构与决策记录（ARCHITECTURE）

## 1. 组件图

```
┌─────────────────────────── Android 手机 ───────────────────────────┐
│                                                                    │
│  ┌──────────────┐   127.0.0.1:8765 (TCP, 长度前缀 JSON-RPC2.0)    │
│  │ Godot 4.8    │◀────────────────────────────────────────┐        │
│  │ 编辑器 APK   │   GMWS MCP 插件（addons/gmws_mcp）      │        │
│  │  + GMWS 插件 │   工具：项目/文件/场景/运行/日志/截图   │        │
│  └──────┬───────┘                                        │        │
│         │ 编辑器 API + 文件                              │        │
│         ▼                                                │        │
│   项目目录（手机存储）＋运行中的游戏（in-editor）        │        │
│                                                          │        │
│  ┌───────────────────────────────────────────────────────┴───┐    │
│  │ Agent 侧（二选一）：                                      │    │
│  │  A. dsh-go 本机引擎（MVP，现成）                          │    │
│  │  B. cloud/agent（Python 纯标准库，独立可复用）            │    │
│  └────────────────────────────────────────────────────────────┘    │
│        │  LLM API（OpenAI 兼容，密钥）                            │
└────────┼──────────────────────────────────────────────────────────┘
         ▼
   云端 LLM（或本地模型网关）
```

## 2. 职责边界

| 组件 | 负责 | 不负责 |
|---|---|---|
| 编辑器 APK | 人用/机用的 Godot 编辑能力宿主 | GMWS 协议 |
| GMWS MCP 插件 | 把编辑器能力暴露为 13 个 MCP 工具；TCP 服务；日志/截图采集 | LLM、对话 |
| Agent（A/B） | 意图理解→工具规划→执行→读回→汇报；对话载体对接 | 编辑器细节 |
| schemas/ | 协议单一真相源；一切实现（设备/mock/文档/CI）以它为准 | — |

## 3. 决策记录（ADR）

**ADR-001 钉 Godot 4.8.x。** 官方 4.8.0 Android editor APK 与 GABE（Gradle 构建环境）均已正式发布可下载（`godotengine.org/download/android`，2026-12 验证 302 可达）。4.7.x 保留为回退。
**ADR-002 主线零 ADB。** 工具侧作为编辑器内插件起 TCP 服务，Agent 与手机同机（dsh-go 本机引擎）或同局域网时走 `127.0.0.1`/手机 IP，无需 ADB、USB、虚拟机。ADB 只作为"部署到第二台设备"的可选能力（ROADMAP）。
**ADR-003 传输 = TCP + 4 字节大端长度前缀 + UTF-8 JSON，JSON-RPC 2.0 的 MCP tools 子集（`initialize`/`tools/list`/`tools/call`）。** Godot 编辑器内无现成 WebSocket Server（`WebSocketPeer` 仅客户端），`PacketPeerTCP` 是最小可靠方案；帧格式自描述、易手搓诊断。将来可套官方 MCP SDK 自定义 transport，协议语义不变。
**ADR-004 单连接 TCP（MVP）。** Agent 会话独占一条连接；新连接挤掉旧连接。并发多 Agent 属二期（多端口/多路复用）。
**ADR-005 Agent 侧纯 Python 标准库。** `urllib` + `socket` + `json`：零依赖安装、零轮子冲突、CI 秒级。LLM 走 OpenAI 兼容 `chat/completions`（function calling），换模型=换 `GMWS_LLM_*` 三个环境变量。
**ADR-006 对话载体可替换。** MVP 用 dsh-go（对话界面/密钥/Agent 循环现成，见 DSH-INTEGRATION.md）；开源仓库只交付工具链。自研 App（二期）复用同一 MCP 协议，不改设备侧。
**ADR-007 工具侧 schema 单一真相源 + 字节级同步。** 设备侧插件内嵌一份 `addons/gmws_mcp/gmws_tools.json`（编辑器离线也能自报工具表）；CI `tests/test_schema_sync.py` 校验与根 `schemas/` 逐字节一致。
**ADR-008 新工程放"编辑器工程同级目录"。** `project_new` 用 `ProjectSettings.globalize_path("res://")` 取工程根，在其父目录建同名工程。避免触碰 Android 应用私有目录权限边界；实机验证项 V3/V4 兜底。
**ADR-009 GDScript 全部外部 API 调用加版本守卫（`has_method` / `ClassDB` 探测）+ 结果回显。** 移动端编辑器仍在官方标注的 experimental 阶段，任何 API 漂移先降级为"带说明的错误"而不是崩溃；验证结果回填 MCP-TOOLS.md。

**ADR-010 Godot 4.8 网络 API 重写 → 版本自适应传输。** 4.8 起 `PacketPeerTCP` 被移除、TCP 服务端改为 `TCPServer`（`is_connection_available()` / `take_connection()` → `StreamPeerTCP`，`get_data(n)` 返回 `[err, PackedByteArray]` 数组，`put_data(bytes)`，无 `close()`，用 `disconnect_from_host()` 与 `get_status()` 判活）；`EditorInterface` 同期删掉 `get_editor_interface()`/`get_root_control()`/`play_editor()`（改用 `Engine.get_singleton("EditorInterface")`、`EditorMainLoop.get_root_control()`、仅留 `play_main_scene()`）。设备侧按 `ClassDB.class_exists("TCPServer")` 运行时双分支：4.8 走新 API、≤4.7 回退 `PacketPeerTCP`，两版本协议行为一致。已用真实 4.8 headless 编辑器逐 API 实证（`ci/godot_check.sh` + `.cache` 探针），4.7 分支待 M2 实机或双跑验证。

## 4. 协议摘要（详见 MCP-TOOLS.md）

- 帧：`[4B 大端长度][UTF-8 JSON]`；JSON-RPC 2.0。
- 方法：`initialize`（报 protocolVersion/serverInfo/capabilities）、`tools/list`、`tools/call`。
- 工具错误按 MCP 语义放进 `result.isError`（不炸 JSON-RPC 帧）；未知方法/未知工具才用 JSON-RPC error。
- 端口默认 8765，`GMWS_MCP_PORT` 可改（设备侧读 `OS.get_environment`）。

## 5. 风险登记

| 风险 | 等级 | 对策 |
|---|---|---|
| 移动编辑器 experimental：UI 未触控适配（官方建议外接键盘/鼠标） | 中 | Agent 不点 UI、只调 API，天然免疫；人用编辑器时二期做触控优化层（ROADMAP） |
| 前台策略杀编辑器后台 TCP | 中 | V11 验证；必要时编辑器保持前台/通知栏保活（dsh-go 侧有后台策略经验） |
| 日志文件位置不确定（V8） | 低 | `logs_tail` 双路：file_logging 文件 + `Engine.get_stdout`（若存在），守卫探测 |
| LLM 成本（截图 base64） | 低 | `screenshot.inline` 默认 false，按需 |
| 4.8→4.9 API 漂移 | 低 | ADR-009 守卫 + 版本钉死 + 迁移脚本 |
