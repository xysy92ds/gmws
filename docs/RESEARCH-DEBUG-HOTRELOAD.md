# 二期调研：断点调试与热重载（R2/R3）

> 来源均为 2026-12 查证（见文末链接）；标「未证实」的条目需 M2 实机或源码复核。
> 目的：给 AI Agent 暴露断点/单步/变量与脚本热更能力，选对通道、定清边界。

## 结论速览

1. **断点/单步/变量走 DAP（Debug Adapter Protocol）**：Godot 4.x 编辑器内置 DAP server（Editor Settings → Network → Debug Adapter，默认端口 **6008**；另有 debug server **6006**、远程调试 **6007**，各版本默认值有差异）。Agent 直接说 DAP 协议（JSON + Content-Length 帧）即可断点/继续/单步/看变量，这是与 VS Code 调试插件同一条公开通道，**不改引擎、不依赖 UI**。
2. 编辑器侧插件（`EditorDebuggerPlugin`）能**观察**断点设置/清除事件（4.5+ 有 `_breakpoint_set_in_tree`/`_breakpoints_cleared_in_tree`/`_goto_script_line`），但**控制**断点/单步的公开 API 在 DAP 通道，不在编辑器插件 API。→ MCP 里断点类工具应由 Agent 直接连 DAP，而非经 GMWS 编辑器插件。
3. 游戏侧可经 `EngineDebugger.register_message_capture("gmws", cb)` 把自定义消息**回传编辑器**（调试器通道），适合做「游戏内状态采样/命令」；但这是 game→editor 方向，agent→game 控制仍建议走 DAP。
4. **热重载**：编辑器「Debug → Synchronize Script Changes」生效时，脚本保存会把改动推给运行中的游戏（编辑器内改即时；外部改动在编辑器获得焦点时同步）；脚本编辑器 `EditorInterface.get_script_editor().reload_open_files()` 可触发重载但**4.7 已知不可靠**（issue #120130）。结构性变更（增删节点/信号/类）仍需重启游戏。
5. 风险等级：DAP 断点类=中（实机）、EngineDebugger 采样=中、热重载=中高（已知不稳定）。

## 远程调试通道

| 通道 | 默认端口 | 用途 | 备注 |
|---|---|---|---|
| Debug Server（DAP） | 6008（从 4.2 起 6006 也有报告） | 外部 IDE 断点/单步/变量（VS Code 用） | Agent 首选；Content-Length 帧 JSON-RPC 风格 |
| Remote Debug | 6007 | 导出的游戏回连编辑器看远程场景树/日志 | `--remote-debug tcp://<ip>:6007` |
| EditorDebuggerSession | （随调试会话） | 插件接收游戏侧消息 | `EngineDebugger.register_message_capture` |

编辑器侧插件骨架（4.5+ 实证签名，见官方文档）：

```gdscript
@tool extends EditorPlugin
class GmwsDebugger extends EditorDebuggerPlugin:
    func _has_capture(prefix): return prefix == "gmws"
    func _capture(message, data, session_id): ...   # 游戏→编辑器自定义消息
    func _setup_session(session_id): ...
    func _breakpoint_set_in_tree(script, line, enabled): ...   # 4.5+
    func _breakpoints_cleared_in_tree(): ...
    func _goto_script_line(script, line): ...
func _enter_tree(): add_debugger_plugin(GmwsDebugger.new())
func _exit_tree(): remove_debugger_plugin(debugger)
```

游戏侧：

```gdscript
func _ready():
    EngineDebugger.register_message_capture("gmws", _on_msg)
    EngineDebugger.send_message("gmws:state", [variables])
```

## 热重载机制与边界

- 编辑器内跑游戏 + 勾选「Synchronize Script Changes」→ 保存脚本即推送（内置编辑器）；外部编辑器改动在编辑器获得焦点时同步。
- 编辑器 API：`EditorInterface.get_script_editor().reload_open_files()`（4.7 实测不可靠，见 issue #120130，建议「变更后焦点/重载+校验」策略）。
- **能热更**：函数体、常量、@export 变量默认值等运行期可替换内容。
- **不能热更（必须重启）**：新增/删除节点或信号、类结构/场景树结构变更、资源依赖变化。
- 结论：MCP 的 `script_reload` 工具语义定为「尽力热更 + 返回是否需要重启」，Agent 据此决定是否 `stop_project`→`run_project`。

## 建议 MCP 工具（R2/R3 二期，复用 GMWS 帧协议，新增独立通道 8766 或并入现服务）

| 工具 | 通道 | 语义 | 实机风险 |
|---|---|---|---|
| `debugger_attach` | DAP 6008 | 建立 DAP 会话（如已有先复用） | 中 |
| `breakpoint_set` / `breakpoint_clear` | DAP | 文件+行号断点增删 | 中 |
| `debug_continue` / `debug_step`（over/in/out） | DAP | 单步控制 | 中 |
| `debug_state` | DAP | 栈帧/作用域变量/求值快照 | 中 |
| `script_reload` | 编辑器插件 | 重载打开的脚本；返回 needs_restart | 中高（#120130） |
| `game_snapshot` | EngineDebugger | 游戏侧主动回传的关键状态 | 中 |

## 依赖与许可

- DAP 协议规范（Microsoft，公开）；Godot 的 DAP 实现为 MIT（引擎内）。
- 客户端实现：官方 MCP SDK 不内置 DAP；建议按 DAP 规范自写薄客户端（约 300 行），或复用 `vscode-jsonrpc`/`debugpy` 的 DAP 客户端（Apache-2.0/MIT，需核版本）。

## 来源

- EditorDebuggerPlugin（4.5/4.7 文档，含 4.5+ 断点钩子）：<https://docs.godotengine.org/en/4.7/classes/class_editordebuggerplugin.html>
- 调试端口与外部编辑器配置（6006/6007/6008）：<https://github.com/godotengine/godot-vscode-plugin/issues/389>
- 远程调试流程（--remote-debug tcp://…:6007）：<https://aceade.net/2025/07/17/godot-how-to-use-remote-debugger>
- Synchronize Script Changes / 热重载行为：<https://gamedev.stackexchange.com/questions/211717/how-can-i-perform-hot-reload-in-godot>
- reload_open_files 不可靠（4.7）：<https://github.com/godotengine/godot/issues/120130>
