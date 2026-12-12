# GMWS 技能参考

## 工具清单（14）

editor_status / project_new / project_open / file_read / file_write / scene_new /
scene_add_node / scene_set_prop / scene_connect_signal / run_project / stop_project /
logs_tail / screenshot / asset_import

完整 schema 与参数见仓库 `docs/MCP-TOOLS.md` 与 `schemas/gmws_tools.json`（单一真相源）。

## 错误语义

- `tools/call` 返回 `isError:true` = 工具执行失败（可读原因在 text），协议帧本身正常。
- 未知工具/未知方法才走 JSON-RPC error（-32601）。
- 超时通常=编辑器在后台，先让用户切前台。

## 文件位置

- 插件：`device/mcp-addon/addons/gmws_mcp/`（5 文件）
- 打包产物：`dist/gmws_mcp-<版本>.zip`（`addons/gmws_mcp/` 布局，可直接解压进任意工程）
- 协议单一真相源：`schemas/gmws_tools.json`
