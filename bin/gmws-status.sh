#!/usr/bin/env bash
# GMWS 一键状态自检：端口/插件版本/工程/最新提交。任何新对话直接跑这一条。
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
echo "▸ 仓库 HEAD: $(git log --oneline -1 2>/dev/null || echo '非 git 仓库')"
python3 - <<'PY'
import socket, sys
sys.path.insert(0, "cloud/agent")
from gmws_agent.mcp_client import McpClient
try:
    c = McpClient("127.0.0.1", 8765, timeout=5)
except OSError:
    print("▸ 编辑器插件: ✗ 未连接（Godot 没开 / 插件未启用 / 编辑器在后台）")
    sys.exit(0)
try:
    r = c.initialize()
    tools = c.tools()
    st = c.tool_text("editor_status")
    print(f"▸ 编辑器插件: ✓ 已连接 server={r['serverInfo']['name']} v{r['serverInfo']['version']} tools={len(tools)}")
    print(f"▸ 工程状态: {st}")
    names = {t['name'] for t in tools}
    print("▸ asset_import:", "✓ 可用" if "asset_import" in names else "✗ 旧插件版本（需重启编辑器升级到 14 工具）")
finally:
    c.close()
PY
echo "▸ 调用示例: PYTHONPATH=cloud/agent python3 ci/gmws_call.py editor_status"
