#!/usr/bin/env bash
# GMWS 一键装插件（幂等）：复制插件到工程 + 自动启用 + 开文件日志
# 用法: bin/gmws-install.sh <工程目录> [--no-logging]
#   例: bin/gmws-install.sh /sdcard/Documents/我的创世神
# 不传工程目录时自动在 /sdcard/Documents、/sdcard/Download 下搜索 project.godot
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/device/mcp-addon/addons/gmws_mcp"
LOGGING=1
PROJ="${1:-}"
[ "${2:-}" = "--no-logging" ] && LOGGING=0

if [ -z "$PROJ" ]; then
  echo "▸ 未指定工程，自动搜索..."
  PROJ=$(find /sdcard/Documents /sdcard/Download -maxdepth 4 -name project.godot 2>/dev/null | head -1 | xargs -r dirname || true)
  [ -n "$PROJ" ] || { echo "✗ 找不到工程，请传参：bin/gmws-install.sh <工程目录>"; exit 1; }
fi
[ -f "$PROJ/project.godot" ] || { echo "✗ 不是 Godot 工程（缺 project.godot）: $PROJ"; exit 1; }

DEST="$PROJ/addons/gmws_mcp"
mkdir -p "$DEST"
cp "$SRC"/*.gd "$SRC"/plugin.cfg "$SRC"/gmws_tools.json "$DEST"/
echo "✓ 插件已复制 → $DEST（$(ls "$DEST" | wc -l) 个文件，含 runtime.gd）"

python3 - "$PROJ/project.godot" "$LOGGING" <<'PY'
import re, sys
path, logging = sys.argv[1], sys.argv[2] == "1"
s = open(path).read()
changed = []

if "res://addons/gmws_mcp/plugin.cfg" in s:
    print("✓ 插件已启用（无需改 project.godot）")
else:
    entry = '"res://addons/gmws_mcp/plugin.cfg"'
    m = re.search(r'\[editor_plugins\][^\[]*?enabled=PackedStringArray\(([^)]*)\)', s, re.S)
    if m:
        paths = [p for p in re.findall(r'"[^"]*"', m.group(1)) if p]
        paths.append(entry)
        s = s.replace(m.group(0), '[editor_plugins]\nenabled=PackedStringArray(%s)' % ", ".join(paths))
    else:
        s = s.rstrip() + '\n\n[editor_plugins]\nenabled=PackedStringArray(%s)\n' % entry
    changed.append("editor_plugins")

# autoload：GMWSRuntime（运行时调试桥，游戏内 127.0.0.1:8766）
if "GMWSRuntime" not in s:
    if "[autoload]" in s:
        i = s.index("[autoload]") + len("[autoload]")
        s = s[:i] + '\nGMWSRuntime="*res://addons/gmws_mcp/runtime.gd"' + s[i:]
    else:
        s = s.rstrip() + '\n\n[autoload]\nGMWSRuntime="*res://addons/gmws_mcp/runtime.gd"\n'
    changed.append("autoload:GMWSRuntime")

if logging and "file_logging/enable_file_logging" not in s:
    if "[debug]" in s:
        i = s.index("[debug]") + len("[debug]")
        s = s[:i] + "\nfile_logging/enable_file_logging=true" + s[i:]
    else:
        s = s.rstrip() + "\n\n[debug]\nfile_logging/enable_file_logging=true\n"
    changed.append("file_logging")

if changed:
    open(path, "w").write(s)
    print("✓ project.godot 已更新（%s）" % ", ".join(changed))
else:
    print("✓ project.godot 无需改动")
PY

echo
echo "下一步（唯一需要人做的）："
echo "  1) 打开 Godot 编辑器并进入该工程（已开则关闭重开）"
echo "  2) 底部输出出现 [gmws-mcp] listening on 127.0.0.1:8765 即成功"
echo "  3) 验收：cd '$ROOT' && PYTHONPATH=cloud/agent python3 ci/m2_accept.py"
