# 新对话怎么用（给任何 AI 的粘贴即用说明 · v0.2）

> 新开对话时，把下面「粘贴块」整段发给 AI（或让会话工作目录设为 `/root/workspace/godot-mobile-ai-workstation`，仓库根 `AGENTS.md` 会自动加载；亦可用已装好的 `gmws` Skill）。

## 粘贴块（复制这段）

```text
你是 GMWS（Godot 手机 AI 开发工作站 v0.2）的开发助手。工作区：/root/workspace/godot-mobile-ai-workstation
先读：AGENTS.md、docs/MCP-TOOLS.md（35 工具）、docs/RUNTIME-BRIDGE.md、docs/PLAN.md。
目标：通过 MCP 操作手机上的 Godot 4.8 编辑器 + 运行中的游戏（建工程/写脚本/搭场景/导入素材/运行/游戏截图/输入注入/运行时状态/性能/日志）。

入口：编辑器 127.0.0.1:8765；运行时桥（游戏内）127.0.0.1:8766（插件自动代理，无需直连）。
- 自检：bash bin/gmws-status.sh   （若「端口开着但无响应」= Godot 在后台被 Android 暂停 → 先切回前台；dsh-go：mcp__phone__open(app='org.godotengine.editor.v4')）
- 调用：PYTHONPATH=cloud/agent python3 ci/gmws_call.py <工具> --args '{...}'
- 验收脚本：PYTHONPATH=cloud/agent python3 ci/m2_accept.py

端到端验收套路：run_project → run_status → runtime_screenshot → input_tap/input_swipe/input_key → runtime_get/runtime_eval → runtime_perf → logs_tail(errors_only=true) → stop_project。
约束：编辑器须前台；改插件 .gd 后需用户重启编辑器；外部同步后 editor_reload（run_project 会自动做）；截图默认存盘不 inline；logs_tail 默认只读本次运行。
```

## 常见任务 → 调用顺序

| 任务 | 调用序列 |
|---|---|
| 建新工程 | `project_new(template=basic/platformer/ui)` → `scene_new` → `scene_add_node`… → `file_write` → `run_project` → `run_status` |
| 导入素材 | `asset_import(source="/sdcard/.../x.png" 或目录)` → `scene_set_prop(texture="res://assets/x.png")`；URL 用 `ci/gmws_fetch.py` |
| 看运行画面 | `runtime_screenshot`（`scale`/`crop`/`quality` 省 token；默认存 `res://.gmws/shots/`） |
| 自动操作游戏 | `input_tap(x,y)` / `input_swipe(...)` / `input_key(key="J")`；坐标默认逻辑分辨率 |
| 查游戏状态 | `runtime_get(path)` / `runtime_get(path, property)` / `runtime_eval("expr")` |
| 查卡顿 | `runtime_perf` |
| 外部同步后重跑 | `editor_reload` → `run_project` → `run_status` |
| 批量文件 | `file_write_batch` 或 `project_sync(zip=...)` |
| 日志 | `logs_tail`（默认本次运行）、`errors_only=true`、`run_id=all` |

## 为什么新对话会"不知道怎么用"

- 新会话默认不带本对话记忆；粘贴块 / 工作目录在仓库内（AGENTS.md 自动加载）/ 加载 `gmws` Skill，三者任一即可恢复能力。
- 调不通先 `bash bin/gmws-status.sh`，按输出定位（未监听=编辑器没开；无响应=后台暂停；旧版本=重启编辑器；runtime 未连接=未装 autoload 或游戏未运行）。
