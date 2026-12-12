#!/usr/bin/env bash
# GMWS GDScript 质量门：用官方 Godot 4.8 headless 校验设备侧插件语法与 API。
# 架构自适应：本机 arm64 下自动下载 ARM64 构建；CI（x86_64）下载 x86_64 构建。
set -euo pipefail
cd "$(dirname "$0")/.."

VER="${GMWS_GODOT_VERSION:-4.8}"
CACHE=".cache/godot"
mkdir -p "$CACHE"
arch="$(uname -m)"
case "$arch" in
  arm64|aarch64)  asset="Godot_v${VER}-stable_linux.arm64.zip"  ; bin="Godot_v${VER}-stable_linux.arm64" ;;
  x86_64) asset="Godot_v${VER}-stable_linux.x86_64.zip" ; bin="Godot_v${VER}-stable_linux.x86_64" ;;
  *) echo "不支持架构 $arch"; exit 1 ;;
esac
if [ ! -x "$CACHE/$bin" ]; then
  echo "▸ 下载 Godot ${VER} (${arch}) headless 编辑器"
  curl -sfL -o "$CACHE/$asset" "https://github.com/godotengine/godot/releases/download/${VER}-stable/$asset"
  unzip -o -q "$CACHE/$asset" -d "$CACHE"
  chmod +x "$CACHE/$bin"
fi

# 组装校验工程：fixtures + 设备侧插件 + schema
PROJ="$CACHE/check_project"
rm -rf "$PROJ" && mkdir -p "$PROJ/addons/gmws_mcp"
cp ci/godot_check/project.godot "$PROJ/"
cp device/mcp-addon/addons/gmws_mcp/*.gd "$PROJ/addons/gmws_mcp/"
cp schemas/gmws_tools.json "$PROJ/addons/gmws_mcp/"

echo "▸ 导入工程（编译全部脚本）"
out1="$("$CACHE/$bin" --headless --path "$PROJ" --import 2>&1)" || true
echo "$out1" | grep -Ei "error|script" | grep -v "0 errors" || true

echo "▸ 逐脚本 check-only（语法+静态 API）"
rc=0
export GODOT_SILENCE_ROOT_WARNING=1
for f in "$PROJ"/addons/gmws_mcp/*.gd; do
  if "$CACHE/$bin" --headless --path "$PROJ" --check-only --script "res://addons/gmws_mcp/$(basename "$f")" >/dev/null 2>&1; then
    echo "  ✓ $(basename "$f")"
  else
    echo "  ✗ $(basename "$f")"
    "$CACHE/$bin" --headless --path "$PROJ" --check-only --script "res://addons/gmws_mcp/$(basename "$f")" 2>&1 | grep -v "^Godot" | head -10 || true
    rc=1
  fi
done
echo "$out1" | grep -qE "SCRIPT ERROR|Parse Error" && rc=1
[ $rc -eq 0 ] && echo "▸ GDScript 校验全部通过" || { echo "▸ GDScript 校验失败"; exit 1; }
