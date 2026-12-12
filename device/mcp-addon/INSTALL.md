# GMWS MCP 插件安装（设备侧）

> **一键方式（推荐）**：`bin/gmws-install.sh <工程目录>` —— 自动复制插件、写 `[editor_plugins]`、开 file_logging，幂等可重复。以下为手动步骤（等价）。

前置：手机已装 Godot 4.8 Android 编辑器（见 `../editor/`）。

## 步骤

1. **把插件拷进项目**：将本目录 `addons/gmws_mcp/` 整体拷到手机上的 Godot 工程根：
   `<工程目录>/addons/gmws_mcp/`（含 plugin.cfg / plugin.gd / mcp_server.gd / tools.gd / gmws_tools.json 共 5 个文件）。
   传文件可用 dsh-go 对话让 Agent 直接写（手机内存储路径），或文件管理器。
2. **启用插件**：编辑器里 `Project → Settings`（项目 → 设置）→ 左侧 `General` → `Add-ons` → 勾选 **GMWS MCP**；弹窗确认启用。
3. **看日志确认**：编辑器输出应出现 `[gmws-mcp] listening on 127.0.0.1:8765`。
4. **连通性自检**（与手机同机或同局域网的终端）：
   ```sh
   cd cloud/agent
   python3 -m gmws_agent --host 127.0.0.1 --port 8765 --check
   ```
   输出 `editor_status` 即通。

## 配置

- 换端口：环境变量 `GMWS_MCP_PORT`（安卓上不可用时，改 `plugin.gd` 里 `DEFAULT_PORT`）。
- 局域网接入（PC 上的 Agent）：监听 0.0.0.0（`PacketPeerTCP.listen` 默认行为），Agent 连手机局域网 IP；注意手机热点/漫游断连。

## 卸载

取消 Add-ons 勾选 → 删除工程内 `addons/gmws_mcp/`。插件只在编辑器内运行，不影响游戏导出。
