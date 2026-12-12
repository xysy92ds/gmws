#!/usr/bin/env bash
# 打包设备侧插件为分发 zip（addons/gmws_mcp 布局，解压即可用）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VER=$(python3 -c "import json;print(json.load(open('schemas/gmws_tools.json'))['protocol']['version'])")
OUT="dist/gmws_mcp-${VER}.zip"
rm -rf dist && mkdir -p dist
(cd device/mcp-addon && zip -q -r "../../$OUT" addons)
sha256sum "$OUT"
echo "✓ 产物: $OUT（解压到工程根即可：unzip -o $OUT -d <工程目录>）"
