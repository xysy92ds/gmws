---
name: gmws
description: GMWS 手机 Godot AI 开发工作站：通过 MCP 工具操作手机上的 Godot 4.8 编辑器（建工程/写 GDScript/搭场景/导入素材/运行/读日志/截图）。当用户要给手机上的 Godot 工程加功能、做游戏、改场景、导入素材、看运行效果时使用。Drive the Godot editor on the phone via MCP tools.
whenToUse: 用户提到 GMWS、手机上的 Godot 工程、给 Godot 加功能/做游戏/搭场景/导入图片音频/跑起来看看日志截图，或需要直接操作手机 Godot 编辑器时。不用于：改 dsh-go App 本身（用 dsh-go-ui）、写 Cordis/网页插件。
---

# GMWS：手机 Godot AI 开发工作站

这个技能只做一件事：**用 MCP 工具驱动手机上的 Godot 编辑器**。仓库根在 `/root/workspace/godot-mobile-ai-workstation`（先读 `AGENTS.md` 最高指示和 `docs/MCP-TOOLS.md` 协议）。

## 1. 先自检（10 秒）

```sh
bash bin/gmws-status.sh
```
输出应含 `编辑器插件: ✓ 已连接 ... tools=14`。若未连接：
- 编辑器没开 → 让用户打开 Godot 并进工程；
- 编辑器在后台 → **Android 会暂停它的主循环**，请用户切到前台；
- 旧版本（tools=13）→ 让用户重启编辑器升级。

## 2. 调用方式

```sh
# 一行式调用（推荐）
PYTHONPATH=cloud/agent python3 ci/gmws_call.py editor_status
PYTHONPATH=cloud/agent python3 ci/gmws_call.py scene_add_node --args '{"scene":"res://ball.tscn","node_name":"Ball","node_type":"Sprite2D"}'
# 列全部工具
PYTHONPATH=cloud/agent python3 ci/gmws_call.py --list
# 全链路验收
PYTHONPATH=cloud/agent python3 ci/m2_accept.py
```
协议：TCP 127.0.0.1:8765，4 字节大端长度前缀 + JSON-RPC 2.0（MCP 子集）。Python 客户端在 `cloud/agent/gmws_agent/mcp_client.py`。

## 3. 常用任务 → 工具序列

| 任务 | 序列 |
|---|---|
| 建新工程 | `project_new(template=basic/platformer/ui)` → `scene_new` → `scene_add_node`×n → `scene_set_prop` → `file_write` 脚本 → `run_project` → `logs_tail` |
| 导入素材 | `asset_import(source="/sdcard/Download/x.png")`；URL 素材用 `python3 ci/gmws_fetch.py <url>`（下载+导入一步）→ `scene_set_prop(texture="res://assets/x.png")` |
| 跑起来看效果 | `run_project` → 等 3s → `logs_tail` → `screenshot` → `stop_project` |
| 改现有场景 | `file_read` / `scene_add_node` / `scene_set_prop` / `scene_connect_signal` |
| 自检场景 | `scene_inspect(scene)` / `file_list` |
| 删除 | `file_delete(path="res://x.gd")` / `scene_remove_node(scene, node_path)`（仅 res://，不能删根节点） |
| 查状态 | `editor_status` |

## 4. 硬约束（违反会白忙）

- **编辑器必须在前台**（否则主循环暂停，调用超时）。
- 改了设备侧 `.gd` 插件文件 → **用户重启编辑器**才生效。
- 素材源必须是手机存储绝对路径（`/sdcard/...`）；网上素材先 `curl` 到 `/sdcard` 再 `asset_import`。
- 场景三件套写在**当前编辑器工程**的 `res://`（不是 `project_new` 新建的工程，除非切过去）。
- 场景写入已做原子写；若编辑器输出偶现瞬时 Parse Error，属扫描撞写盘噪音，不影响文件。

## 5. 装插件到新工程（一键、幂等）

```sh
bin/gmws-install.sh /sdcard/Documents/<工程名>   # 复制插件+启用+开日志
```
手动路径：把 `addons/gmws_mcp/` 5 文件拷进工程，并在 `Project → Settings → General → Add-ons` 启用。
