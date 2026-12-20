#!/usr/bin/env bash
# GMWS 一键状态自检：编辑器/运行时桥/工程/工具数 + 可操作提示。任何新对话直接跑这一条。
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
echo "▸ 仓库 HEAD: $(git log --oneline -1 2>/dev/null || echo '非 git 仓库')"
python3 - <<'PY'
import socket, sys, time
sys.path.insert(0, "cloud/agent")
from gmws_agent.mcp_client import McpClient

def probe(port):
    s = socket.socket(); s.settimeout(2)
    try:
        s.connect(("127.0.0.1", port)); return "open"
    except OSError:
        return "closed"
    finally:
        s.close()

def call(port, timeout=5):
    try:
        c = McpClient("127.0.0.1", port, timeout=timeout)
        c.initialize()
        return c
    except socket.timeout:
        return "timeout"
    except OSError:
        return "closed"

p = probe(8765)
if p == "closed":
    print("▸ 编辑器插件: ✗ 未监听 127.0.0.1:8765")
    print("  → 请打开 Godot 编辑器进工程；若在后台，Android 会暂停主循环：")
    print("    dsh-go 里：mcp__phone__open(app='org.godotengine.editor.v4') 把 Godot 拉回前台再重试")
elif p == "open":
    c = call(8765)
    if c == "timeout":
        print("▸ 编辑器插件: ⚠ 端口开着但没有响应——Godot 很可能在后台（被 Android 暂停）或有弹窗挡着")
        print("  → 把 Godot 切回前台（或关掉弹窗）再试；不是插件挂了")
    elif c == "closed":
        print("▸ 编辑器插件: ✗ 连接被拒")
    else:
        try:
            r = c.initialize(); ts = c.tools()
            print(f"▸ 编辑器插件: ✓ server={r['serverInfo']['name']} v{r['serverInfo']['version']} tools={len(ts)}")
            try: print("▸ 工程: " + c.tool_text("editor_status"))
            except Exception as e: print("▸ 工程: (读取失败)", e)
            c.close()
        except socket.timeout:
            print("▸ 编辑器插件: ⚠ 初始化超时——Godot 可能在后台/卡住；切前台重试")

rp = probe(8766)
if rp == "open":
    c = call(8766, 4)
    if isinstance(c, McpClient):
        try:
            print("▸ 运行时桥: ✓ 游戏在跑：" + c.tool_text("runtime_status"))
            c.close()
        except Exception as e:
            print("▸ 运行时桥: ⚠ 端口开着但无响应：", e)
    else:
        print("▸ 运行时桥: ⚠ 8766 端口开着但无响应（游戏卡住？）")
else:
    print("▸ 运行时桥: - 游戏未运行（或工程未注入 GMWSRuntime autoload）")
PY
echo "▸ 调用示例: PYTHONPATH=cloud/agent python3 ci/gmws_call.py editor_status"
echo "▸ 一键装插件: bin/gmws-install.sh <工程目录>"
