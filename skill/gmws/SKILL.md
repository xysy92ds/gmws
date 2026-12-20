---
name: gmws
description: GMWS 手机 Godot AI 开发工作站（v0.2）：通过 MCP 工具操作手机上的 Godot 4.8 编辑器并驱动运行中的游戏（建工程/写 GDScript/搭场景/导入素材/运行/游戏截图/输入注入/运行时状态/性能/日志）。当用户要给手机上的 Godot 工程加功能、做游戏、改场景、导入素材、端到端验收玩法、看运行画面或查卡顿原因时使用。Drive the Godot editor and the running game on the phone via MCP.
whenToUse: 用户提到 GMWS、手机上的 Godot 工程、给 Godot 加功能/做游戏/搭场景/导入图片音频/跑起来看看/自动试玩验收/查性能卡顿，或需要直接操作手机 Godot 编辑器与运行中游戏时。不用于：改 dsh-go App 本身（用 dsh-go-ui）、写 Cordis/网页插件。
---

# GMWS：手机 Godot AI 开发工作站（v0.2，35 工具）

**定位：让 AI 能端到端验收游戏**——编辑器自动化只是底座，运行时桥（游戏截图/输入/状态/性能）才是闭环。
仓库：`/root/workspace/godot-mobile-ai-workstation`（先读 `AGENTS.md`、`docs/MCP-TOOLS.md`、`docs/RUNTIME-BRIDGE.md`）。

## 1. 先自检（10 秒）

```sh
bash bin/gmws-status.sh
```
- `编辑器插件 ✓ tools=35` → 可干活。
- `未监听` → Godot 没开/没进工程。
- `端口开着但无响应` → **Godot 在后台被 Android 暂停了**：把 Godot 切回前台再试（dsh-go 里可 `mcp__phone__open(app='org.godotengine.editor.v4')`）。也看是不是有编辑器弹窗挡着。
- `运行时桥 - 游戏未运行` → 正常；`run_project` 后应出现 `游戏在跑`。
- 旧版本（tools<35）→ 让用户重启编辑器。

## 2. 调用方式

```sh
# 一行式（推荐）
PYTHONPATH=cloud/agent python3 ci/gmws_call.py <工具> --args '{...}'
PYTHONPATH=cloud/agent python3 ci/gmws_call.py --list
# 直连运行时桥（游戏内 8766；一般不用，插件会代理）
PYTHONPATH=cloud/agent python3 ci/gmws_call.py --port 8766 runtime_status
# 全链路验收（只读）
PYTHONPATH=cloud/agent python3 ci/m2_accept.py
```
协议：TCP 127.0.0.1:8765（编辑器）/ 8766（游戏内运行时桥），4B 大端长度前缀 + JSON-RPC 2.0。

## 3. 任务 → 工具序列

| 任务 | 序列 |
|---|---|
| 建新工程 | `project_new(template=basic/platformer/ui)` → `scene_*` → `file_write` → `run_project` → `run_status` |
| 改场景/写脚本 | `editor_reload`（外部改过文件时）→ `scene_*` / `file_write_batch` → `run_project` |
| **端到端验收玩法** | `run_project` → `run_status` → `runtime_screenshot` → `input_tap/input_swipe/input_key` → `runtime_get/runtime_eval/runtime_tree` → `runtime_perf` → `logs_tail(errors_only)` → `stop_project` |
| 看运行画面 | `runtime_screenshot`（默认存 `res://.gmws/shots/` 返回路径；`scale`/`crop`/`quality` 省 token；`inline` 默认关） |
| 点按钮/摇杆/按键 | `input_tap(x,y)` / `input_swipe(x1,y1,x2,y2)` / `input_key(key="J")` 或 `action="ui_accept"`；坐标默认**逻辑分辨率** |
| 查游戏状态 | `runtime_get(path)`（列脚本变量 HP/分数/状态）或 `runtime_get(path, property)`；`runtime_eval("hp + 1")` |
| 查性能卡顿 | `runtime_perf`（FPS 均/最小/最大、帧时间、内存、节点、draw calls） |
| 外部同步后 | `editor_reload`（scan+重载场景/脚本）；`run_project` 也会自动做 |
| 批量传文件 | `file_write_batch`（文本 map）或 `project_sync(zip=...)`（大工程/带资源，跳 .godot/addons） |
| 导入素材 | `asset_import(source="/sdcard/.../文件或目录", dest="res://assets/...")`；URL 先 `python3 ci/gmws_fetch.py <url>` |
| 日志 | `logs_tail` 默认只读**本次运行**；`errors_only=true`、`since_s`、`max_bytes`、`run_id=all`（全部历史） |
| 删除 | `file_delete`（仅 res://）/ `scene_remove_node`（不可删根） |

## 4. 硬约束与 FAQ

- **编辑器必须在前台**；后台时 Android 暂停主循环 → 调用超时。超时先切前台，不是插件挂了。
- **改了设备侧 .gd 插件文件 → 用户重启编辑器**才生效；`bin/gmws-install.sh <工程>` 可一键装（含 runtime autoload，幂等）。
- **运行时桥**：工程 `[autoload] GMWSRuntime="*res://addons/gmws_mcp/runtime.gd"`；没装时 `runtime_*` 返回明确错误。`run_status` 看 `runtime=` 是否连上。
- **run_project 可能跑旧内容？** v0.2 起：run 前自动 `editor_reload` + 主场景校验，返回 `run_id`；用 `run_status` 确认 playing/scene/errors。外部同步后建议显式 `editor_reload` 再 run。
- **游戏内节点是代码建的**：静态 `scene_inspect` 看不到；用 `runtime_tree`/`runtime_get`。
- **截图存哪**：`runtime_screenshot` 返回的绝对路径在手机 `/sdcard/Documents/<工程>/.gmws/shots/`，可直接读/给用户看。
- **输入注入**：ScreenTouch/Drag + 自动模拟鼠标事件都会发；显式 `pressed=true, hold_ms=0` 可保持按住，`pressed=false` 抬起。
- **多代理**：编辑器服务多连接（≤12），不再互踢；写操作仍建议 Lead 串行。
- **后台常驻**：不做（要原生前台服务）；替代：游戏逻辑可在桌面 headless 跑（runtime 除截图外可用）。
- 截图在 headless 下失败是预期；真机等首帧后可用。

## 5. 装插件 / 更新

```sh
bin/gmws-install.sh /sdcard/Documents/<工程>   # 复制插件(含 runtime.gd) + 写 autoload/editor_plugins/file_logging
bash bin/gmws-status.sh                        # 重启编辑器后应 tools=35
```
