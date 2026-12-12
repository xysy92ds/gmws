# GMWS Demo：真实 Godot 4.8 headless 编辑器 E2E 结果

> 执行：lead（demo 队友搭好脚手架后由 lead 接手执行）｜日期：2026-12-12｜代码：`3eb58df` + 本次修复提交
> 环境：`.cache/Godot_v4.8-stable_linux.arm64`（官方 4.8-stable，真实编辑器进程）、`.cache/demo_project`（插件启用）、
> 客户端 `cloud/agent` 的 `McpClient`（TCP 127.0.0.1:8765，4B 大端长度前缀 JSON-RPC2.0）

## 结论速览

- **13 工具全部真实注册可见**（tools/list 与 schema 一致，顺序一致）
- **7/13 工具真实跑通**：initialize、editor_status、project_new、file_read、scene_new、scene_add_node、scene_set_prop、scene_connect_signal（8 项含 initialize）
- **5 项 headless 环境受限（非代码缺陷，实机 M2 验证）**：run_project / stop_project / screenshot（皆因 headless 无 EditorInterface 单例）、logs_tail（无运行日志）
- **E2E 发现并修复 5 个真实 bug**（见下表「发现」列）——headless E2E 的核心价值

## 真实调用结果

| # | 工具 | 结果 | 真实返回摘要 | 发现 |
|---|---|---|---|---|
| 1 | initialize | ✅ | `{name: gmws-mcp, version: 0.1.0}` | — |
| 2 | tools/list | ✅ | 13 个，与 `schemas/gmws_tools.json` 一致 | — |
| 3 | editor_status | ✅ | `godot=4.8-stable (official) ... uptime=2.1s running=false` | 工程名在 headless 下取不到（`project=?`），实机再验 |
| 4 | project_new | ✅ | `created at .cache/demo-bounce (5 files)` | — |
| 5 | file_read | ✅ | 正确读回 main.gd 全文 | **E2E 发现**：绝对路径被拼到工程根 → 已修（`/` 开头直通） |
| 6 | scene_new | ✅ | `res://ball.tscn (root Node2D)` | — |
| 7 | scene_add_node | ✅ | `added Ball(Sprite2D) under root` | **E2E 发现**：子节点 `owner` 未设 → pack 不落盘 → 已修 |
| 8 | scene_set_prop | ✅ | `set Ball.position = {x:100,y:200}` | **E2E 发现**：① 场景缓存读到旧版 → CACHE_MODE_IGNORE；② `{x,y}`/`[x,y]` 不自动转 Vector2 → 已加类型强制 |
| 9 | scene_connect_signal | ✅ | `connected Ball.visibility_changed -> Ball.on_hit` | **E2E 发现**：连接缺 `CONNECT_PERSIST` → pack 丢弃 → 已修 |
| 10 | stop_project | ⚠️ | `EditorInterface 不可用`（headless 无编辑器单例） | 实机 M2-V7 |
| 11 | run_project | ⚠️ | `EditorInterface 不可用（非编辑器环境）` | 实机 M2-V7 |
| 12 | logs_tail | ⚠️ | `无日志（游戏未运行过，或 file_logging 未生效）` | 实机 M2-V8 |
| 13 | screenshot | ⚠️ | `EditorInterface 不可用（非编辑器环境）` | 实机 M2-V9 |

## 落盘证明（`.cache/demo_project/ball.tscn`，真实产物）

```ini
[gd_scene format=3 uid="uid://b36kdpm0y3gwr"]

[node name="ball" type="Node2D" unique_id=1684782444]

[node name="Ball" type="Sprite2D" parent="." unique_id=1083985149]
position = Vector2(100, 200)

[connection signal="visibility_changed" from="Ball" to="Ball" method="on_hit"]
```

## 复现（一条命令）

```sh
cd /root/workspace/godot-mobile-ai-workstation
GODOT_SILENCE_ROOT_WARNING=1 .cache/Godot_v4.8-stable_linux.arm64 -e --headless \
  --path .cache/demo_project --quit-after 3600 &     # 起真实编辑器（插件自启，端口 8765）
sleep 15 && PYTHONPATH=cloud/agent python3 .cache/e2e_client.py
```

## 对 docs/PLAN.md M2 清单的影响

| V 项 | 状态变化 |
|---|---|
| V2（插件 listen 127.0.0.1:8765） | **headless 已证**（真实编辑器进程 listening），Android 实机仍待 M2 |
| V3/V4（globalize_path/同级目录建工程） | **逻辑已证**（headless 真实写出 5 文件），Android 存储路径仍待 M2 |
| V5/V6（文本 .tscn 写回、节点/属性/信号保存） | **已证**（真实 .tscn 落盘，含 position 与 connection） |
| V7/V8/V9（运行/日志/截图） | 仍待实机（headless 无渲染/EditorInterface） |
| V13（4.8 传输分支） | **headless 已证**（TCPServer+StreamPeerTCP 收发帧正常）；4.7 回退分支仍待双跑 |

## 遗留实机项（M2 手机侧勾选）

- V7：`run_project` / `stop_project`（手机编辑器内能否 in-editor 运行）
- V8：`logs_tail`（file_logging 日志实际文件名/位置）
- V9：`screenshot`（手机视口取图）
- V1：APK 安装与 Vulkan 可用性
- V11：dsh-go 或 python 客户端长会话稳定性

## 真机 M2 结果（2026-12-12，Android 编辑器 4.8.stable）

| 工具 | 结果 | 说明 |
|---|---|---|
| initialize / tools/list | ✅ | 13 工具，手机侧 127.0.0.1:8765 |
| editor_status | ✅ | `godot=4.8-stable (official) project=我的创世神`（手机可取工程名） |
| run_project | ✅ | `play_main_scene`，游戏实例真实启动 |
| logs_tail | ✅ | `user://logs/godot.log`（引擎源码实证路径），读到游戏启动日志 |
| screenshot | ✅ | `EditorInterface.get_base_control()` 2266×1080 存 `user://gmws_screenshot.png` |
| stop_project | ✅ | `stop_playing_scene` |
| project_new | ✅ | 手机 `/storage/emulated/0/Documents/gmws-demo` 5 文件落盘 |
| scene_new / add_node / set_prop / connect_signal | ✅ | 真实 `.tscn` 落盘（position + connection 均在） |

### 真机暴露并修复的 4 个跨平台差异（桌面 headless 全绿也发现不了）

1. `put_data` 返回值：桌面 `[err, sent]` 数组 / Android `Error(int)` → 双类型兼容
2. `EditorInterface` 强转 `as EditorInterface` 触发 VM opcode 31 → 改 `Object` 动态调用
3. 停止方法名：`stop_playing_scene`（非 `stop_playing`）
4. 截图入口：`get_base_control()`（`get_root_control` 在 4.8 已删）；日志路径 `user://logs/godot.log`
5. 单连接死锁：旧客户端断开后 `get_status` 不更新 → 新连接强制挤掉旧连接（ADR-004 落地）

### 复现

```sh
cd /root/workspace/godot-mobile-ai-workstation
PYTHONPATH=cloud/agent python3 ci/m2_accept.py    # 编辑器在前台时运行
```

## M3 全流程演示（2026-12-12，手机真机）

一条链跑通（全部经 MCP，无人手动操作）：

```
run_project  → main scene started
logs_tail    → [gmws] 我的创世神 主场景已启动
               [demo] bounce #1
               [demo] bounce #2
screenshot   → saved user://gmws_screenshot.png (2266x1080)
stop_project → game stopped via stop_playing_scene
```

演示内容：`main.gd` 改成自绘小球（`_draw` + 重力/反弹），弹跳时打印日志、更新 Label 计数。
→ **建工程 → 写脚本 → 搭场景 → 运行 → 读日志 → 截图 → 停止** 全链路在 Android 真机闭环。
