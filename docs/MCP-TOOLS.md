# GMWS 协议与工具规范（MCP-TOOLS）

> 单一真相源：`schemas/gmws_tools.json`（20 工具）。本文档与其同步（CI 校验名称集合一致）。
> 实机验证结果按 docs/PLAN.md 清单（V1–V12）回填到各工具条目。

## 1. 传输与帧

- 传输：TCP（默认 `127.0.0.1:8765`；局域网场景监听 0.0.0.0，Agent 连手机 IP）。
- 帧：4 字节**大端**长度前缀 + UTF-8 JSON 消息（JSON-RPC 2.0）。
- 会话：单连接独占；新连接挤掉旧连接（ADR-004）。
- MCP 方法：`initialize` → `tools/list` → `tools/call`（重复 `tools/call`）。
- 引擎版本双分支（ADR-010）：4.8 用 `TCPServer`+`StreamPeerTCP`（`get_data(n)` 返回 `[err, bytes]` 数组）；≤4.7 回退 `PacketPeerTCP` 旧签名。设备侧运行时按 `ClassDB.class_exists("TCPServer")` 选择，帧协议对客户端不变。

示例（帧体）：

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"scene_new","arguments":{"name":"ball.tscn","root_type":"Node2D"}}}
{"jsonrpc":"2.0","id":1,"result":{"content":[{"type":"text","text":"created res://ball.tscn (root Node2D)"}],"isError":false}}
```

错误语义：
- 工具执行失败 → `result` 带 `isError:true`，text 为可读原因（MCP 语义，不断帧）。
- 未知方法 / 帧解析失败 → JSON-RPC `error`（code -32601 / -32700）。

## 2. 工具表（20）

| # | 工具 | 参数 | 返回（text 摘要） | 实机验证 |
|---|---|---|---|---|
| 1 | `editor_status` | — | godot_version / project_dir / project_name / mcp_port / uptime_s / running | V1 |
| 2 | `project_new` | `name`, `title?`, `template?`(basic/platformer/ui) | 新建工程脚手架（含模板） | V3 V4 |
| 3 | `project_open` | `name` | 重启编辑器实例切换工程 | V10 |
| 4 | `file_read` | `path` | 文本内容（二进制→base64 标记） | V3 |
| 5 | `file_write` | `path`,`content`,`create_dirs?=true` | 写入字节数 | V3 |
| 6 | `scene_new` | `name`,`root_type?="Node"` | 文本版 .tscn | V5 |
| 7 | `scene_add_node` | `scene`,`node_name`,`node_type`,`parent?` | 节点路径 | V6 |
| 8 | `scene_set_prop` | `scene`,`node_path`,`property`,`value` | 已保存 | V6 |
| 9 | `scene_connect_signal` | `scene`,`from_node`,`signal`,`to_node`,`method` | 已保存 | V6 |
| 10 | `run_project` | — | 主场景已启动 | V7 |
| 11 | `stop_project` | — | 已停止 | V7 |
| 12 | `logs_tail` | `lines?=50`, `level?=all|error` | 最近 N 行日志（可按错误过滤） | V8 |
| 13 | `screenshot` | `inline?=false` | PNG 路径（+base64） | V9 |
| 14 | `asset_import` | `source`(绝对路径), `dest?`, `overwrite?=true` | 复制素材到 res:// 并触发导入扫描 | M2 已验（复制/落盘），图片/音频/模型通用 |
| 15 | `file_delete` | `path`（仅 res://） | 删文件 + 清理 .uid/.import + 扫描 | 防误删：仅允许 res:// |
| 16 | `scene_remove_node` | `scene`, `node_path` | 删节点并保存 .tscn | 不允许删根节点 |
| 17 | `scene_inspect` | `scene` | 导出场景树（路径/类型/位置/文本） | Agent 自检场景用 |
| 18 | `file_list` | `dir?=res://` | 递归列工程文件（跳 .import/.godot） | 工程地图 |
| 19 | `resource_create` | `path`, `type`, `properties?` | 建 .tres（RectangleShape2D 等） | 物理/曲线资源 |
| 20 | `resource_set` | `path`, `property`, `value` | 改 .tres 属性 | — |

## 3. 各工具实现要点（设备侧）

- **project_new**：`ProjectSettings.globalize_path("res://")` 取工程根 → 父目录建 `<name>/`（ADR-008）。写 `project.godot`：`[application] run/main_scene="res://main.tscn"`、`[debug] file_logging/enable_log_file=true`。参考产物见 `examples/hello-world/`。
- **场景三件套（6–9）**：`load()` PackedScene → `instantiate()` → 改（`ClassDB.instantiate(type)` / `set()` / `connect()`）→ 新 `PackedScene.pack()` → `ResourceSaver.save()` 到 `.tscn`（文本格式）。
- **run_project / stop_project**：`EditorInterface.get_editor_interface()` 守卫链：`play_main_scene` → `play_editor`（4.x 均有，移动端 in-editor 运行能力待 V7 确认）；停止用 `stop_playing`。
- **logs_tail**：双路守卫——① `Engine` 有 `get_stdout` 则取引擎标准输出；② 扫 `user://` 下 file_logging 产生的日志文件取尾部（V8 确认实际文件名）。
- **screenshot**：`EditorInterface.get_root_control()`（守卫）→ 视口 `get_texture().get_image().save_png(user://screenshot.png)`；`inline=true` 附带 base64。
- **project_open**：`OS.execute`/重启自身实例（V10；失败时降级为"请手动切工程"提示，不崩）。

## 4. 给 LLM 的使用约定（system prompt 里内置）

1. 先 `editor_status` 确认状态，再动手。
2. 建游戏顺序：`project_new` → `scene_new` → `scene_add_node`×n → `scene_set_prop`（挂 texture 时先 `file_write` 资源）→ `file_write` 主脚本 → `run_project` → `logs_tail` 自检 → `stop_project`。
3. 报错时读 `logs_tail` 的堆栈定位，改文件再跑，最多重试 3 次，仍失败就把日志摘要如实汇报。
4. 截图默认不请求（token 成本）；用户要看效果时才 `screenshot inline=true`。
