# GMWS 协议与工具规范（MCP-TOOLS · v0.2）

> 单一真相源：`schemas/gmws_tools.json`（**35 个工具**）。本文档与其同步（CI 校验名称集合一致）。
> 运行时桥设计/验收见 [RUNTIME-BRIDGE.md](RUNTIME-BRIDGE.md)。

## 1. 传输与帧

- 传输：TCP。编辑器服务默认 `127.0.0.1:8765`；运行时桥（游戏内）默认 `127.0.0.1:8766`。
- 帧：4 字节**大端**长度前缀 + UTF-8 JSON 消息（JSON-RPC 2.0 的 MCP tools 子集：`initialize`/`tools/list`/`tools/call`）。
- 客户端：`cloud/agent/gmws_agent/mcp_client.py`；一行式 `ci/gmws_call.py`（`--port 8766` 可直连运行时桥）。
- **多客户端**：编辑器服务最多 12 个并发连接，各连接独立收发，不再互踢。运行时桥用串行队列执行（带 await 的输入动作不交叉）。
- 错误语义：工具执行失败 → `result.isError=true` + text 原因（协议帧正常）；未知方法 → JSON-RPC error（-32601）。
- 编辑器服务 API 版本：`gmws-mcp 0.2.0`；运行时桥 `gmws-runtime 0.2.0`。
- 引擎版本双分支（ADR-010）：4.8 用 `TCPServer`+`StreamPeerTCP`；≤4.7 回退 `PacketPeerTCP`。运行时桥仅 4.8（工程钉 4.8）。

## 2. 工具总表（35）

### 2.1 编辑器与工程（15）

| # | 工具 | 参数 | 说明 |
|---|---|---|---|
| 1 | `editor_status` | — | 引擎版本/工程/MCP 端口/uptime/running |
| 2 | `project_new` | `name`, `title?`, `template?`(basic/platformer/ui) | 新建工程脚手架（含 GMWSRuntime autoload） |
| 3 | `project_open` | `name` | 切工程（Android 上不可靠，建议手动重开工程） |
| 4 | `file_read` | `path` | 读文本（二进制→base64 标记） |
| 5 | `file_write` | `path`, `content`, `create_dirs?` | 写文本 |
| 6 | `file_write_batch` | `files:{path:content}` | 批量写文本文件 |
| 7 | `file_delete` | `path`（仅 res://） | 删文件 + 清理 .uid/.import + 扫描 |
| 8 | `file_list` | `dir?`, `glob?`, `with_meta?` | 列工程文件（含 size/mtime 可选） |
| 9 | `asset_import` | `source`(/sdcard 或 res://，文件或目录), `dest?`, `overwrite?` | 导入素材（目录递归、触发扫描） |
| 10 | `project_sync` | `zip`, `preserve_addons?=true`, `exclude?` | 从 zip 同步工程（跳 .godot/addons），自动 reload |
| 11 | `resource_create` | `path`, `type`, `properties?` | 建 .tres（RectangleShape2D 等） |
| 12 | `resource_set` | `path`, `property`, `value` | 改 .tres |
| 13 | `editor_reload` | `set_auto_reload?=true` | 外部改动后：scan→重载打开场景→重载脚本→再 scan |
| 14 | `run_project` | — | 先 reload 校验主场景，再运行；返回 `run_id`/`main_scene` |
| 15 | `run_status` | — | playing/scene/run_id/runtime 连接/本次日志错误数 |

### 2.2 场景编辑（6）

| # | 工具 | 参数 | 说明 |
|---|---|---|---|
| 16 | `scene_new` | `name`, `root_type?` | 新建文本 .tscn |
| 17 | `scene_add_node` | `scene`, `node_name`, `node_type`, `parent?` | 加节点（owner 正确，可落盘） |
| 18 | `scene_set_prop` | `scene`, `node_path`, `property`, `value` | 设属性（JSON {x,y}→Vector2；`"res://x.png"`→资源） |
| 19 | `scene_connect_signal` | `scene`, `from_node`, `signal`, `to_node`, `method` | 连信号（带 CONNECT_PERSIST） |
| 20 | `scene_remove_node` | `scene`, `node_path` | 删节点（不可删根） |
| 21 | `scene_inspect` | `scene` | 静态场景树（路径/类型/位置/文本） |

### 2.3 编辑器观测 / 运行 / 日志（4）

| # | 工具 | 参数 | 说明 |
|---|---|---|---|
| 22 | `screenshot` | `inline?` | 编辑器视口截图（PNG 存 user://gmws_screenshot.png） |
| 23 | `logs_tail` | `lines?=50`, `run_id?="last"`, `errors_only?`, `since_s?`, `max_bytes?=65536`, `level?` | **默认只读本次运行**；可只留错误；可截断字节 |
| 24 | `stop_project` | — | 停止游戏 |
| 25 | `resource_create`/`resource_set` | 见 2.1 | — |

（`asset_import` 见 2.1。）

### 2.4 运行时桥（游戏内，经插件代理；21–31 中的 11 个）

| # | 工具 | 参数 | 说明 |
|---|---|---|---|
| 26 | `runtime_status` | — | pid/uptime/FPS/当前场景/视口 |
| 27 | `runtime_screenshot` | `path?`, `crop?=[x,y,w,h]`, `scale?`, `quality?`, `inline?=false` | **游戏画面**截图，默认存 `res://.gmws/shots/` 返回绝对路径 |
| 28 | `runtime_perf` | — | FPS 当前/均/最小/最大、帧时间、内存、节点/对象、draw calls、显存 |
| 29 | `runtime_tree` | `max_depth?=5`, `max_nodes?=400` | 运行时节点树（含代码创建的节点） |
| 30 | `runtime_get` | `path`, `property?` | 读属性/脚本变量（不传 property 列全部脚本变量） |
| 31 | `runtime_set` | `path`, `property`, `value` | 改运行时属性/脚本变量 |
| 32 | `runtime_call` | `path`, `method`, `args?` | 调节点方法 |
| 33 | `runtime_eval` | `expr`, `path?`, `args?` | GDScript 表达式求值（base=当前场景） |
| 34 | `input_tap` | `x`, `y`, `space?="logical"`, `hold_ms?=60` | 点按（ScreenTouch + 模拟鼠标；回执） |
| 35 | `input_swipe` | `x1`,`y1`,`x2`,`y2`, `duration_ms?=300`, `steps?=10`, `space?` | 滑动 |
| 36 | `input_key` | `key?`/`action?`, `pressed?`, `hold_ms?=80` | 按键/动作；显式 pressed 可保持按住 |

> 编号 26–36 为运行时工具；总数以 schema 为准（35 个不重复工具名，上表含分节重复展示）。

## 3. 常用流程

**端到端验收一个玩法（AI 自测循环）**
```text
run_project → run_status（确认 playing + run_id + runtime 连上）
→ runtime_screenshot（看画面）→ input_tap/input_swipe/input_key（操作）
→ runtime_get / runtime_eval / runtime_tree（查 HP/分数/状态）
→ runtime_perf（卡不卡）→ logs_tail(errors_only) → stop_project
```

**外部同步后重跑**
```text
（外部 rsync/写文件）→ editor_reload → run_project → run_status
```
`run_project` 内部也会自动做一次 reload；若 `run_status` 里 `runtime=未连接`，检查工程是否装了 `GMWSRuntime` autoload 并重启编辑器。

**run_id 与日志**
`run_project` 返回 `r<unix秒>`；`logs_tail` 默认 `run_id=last`（本次运行的最新日志，优先含 `OpenGL API` 的游戏日志）；`run_id=all` 才看全部历史；`errors_only=true` 只回错误行。

## 4. 给 LLM 的使用约定

1. 先 `bash bin/gmws-status.sh`；未连接时先把 Godot 切前台（dsh-go：`mcp__phone__open(app='org.godotengine.editor.v4')`）。
2. 运行前 `run_project` → `run_status` 核对；运行中操作走 `input_*`；状态走 `runtime_get/eval`；画面走 `runtime_screenshot`（默认存盘，别用 inline）。
3. 外部改了工程文件：`editor_reload` 或直接 `run_project`（自动 reload）。
4. 报错先 `logs_tail(errors_only=true)`；卡顿先 `runtime_perf`。
5. 截图默认不 inline；日志默认限量只读本次。
6. 每个工具失败时看 text 里的下一步建议（切前台/装 autoload/重载）。
