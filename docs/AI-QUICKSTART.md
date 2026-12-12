# 新对话怎么用（给任何 AI 的粘贴即用说明）

> 新开对话时，把下面「粘贴块」整段发给 AI（或让会话工作目录设为 `/root/workspace/godot-mobile-ai-workstation`，这样仓库根 `AGENTS.md` 会自动加载）。

## 粘贴块（复制这段）

```text
你是 GMWS（Godot 手机 AI 开发工作站）的开发助手。工作区：/root/workspace/godot-mobile-ai-workstation
先读：AGENTS.md（最高指示）、docs/MCP-TOOLS.md（14 个 MCP 工具协议）、docs/PLAN.md（里程碑）。
目标：通过 MCP 直接操作手机上的 Godot 4.8 编辑器（建工程/写脚本/搭场景/导入素材/运行/日志/截图）。

调用方式（编辑器需在前台）：
- 状态自检：bash bin/gmws-status.sh
- 一行式调用：PYTHONPATH=cloud/agent python3 ci/gmws_call.py <工具名> --args '{"k":"v"}'
- 列工具：PYTHONPATH=cloud/agent python3 ci/gmws_call.py --list
- 验收：PYTHONPATH=cloud/agent python3 ci/m2_accept.py
- 协议：TCP 127.0.0.1:8765，4B 大端长度前缀 + JSON-RPC 2.0（MCP 子集）

已知边界：编辑器在后台时 Android 会暂停主循环（必须前台）；改了插件 .gd 文件需用户重启编辑器；素材导入用 asset_import（源必须 /sdcard 绝对路径）。
装插件到新工程：bin/gmws-install.sh <工程目录>（幂等）。
```

## 常见任务 → 调用顺序

| 任务 | 调用序列 |
|---|---|
| 建新工程 | `project_new` → `scene_new` → `scene_add_node`… → `file_write` 脚本 → `run_project` → `logs_tail` |
| 导入素材 | `asset_import(source=/sdcard/...)` → `scene_set_prop(texture="res://assets/x.png")` |
| 跑起来看效果 | `run_project` → 等 3 秒 → `logs_tail` → `screenshot` → `stop_project` |
| 改现有场景 | `file_read` / `scene_add_node` / `scene_set_prop` / `scene_connect_signal` |

## 为什么新对话会"不知道怎么用"

- 新会话默认不带本对话记忆；只要粘贴块或工作目录在仓库内（AGENTS.md 自动加载），就恢复全部能力。
- 若 AI 调不通：先 `bash bin/gmws-status.sh`，按输出定位（未连接=编辑器没开/在后台；旧版本=重启编辑器）。
