#!/usr/bin/env bash
# GMWS — 下载官方 Godot Android 编辑器 + GABE（URL 2026-12-12 已验证 302 可达）
# 用法: ./download_editor.sh [版本=4.8] [输出目录=./downloads]
set -euo pipefail

VERSION="${1:-4.8}"
OUT_DIR="${2:-$PWD/downloads}"
mkdir -p "$OUT_DIR"

# 官方下载端点（302 → godot-releases 对象存储）
EDITOR_URL="https://downloads.godotengine.org/?version=${VERSION}&flavor=stable&slug=android_editor.apk&platform=android.apk"
# GABE：Gradle 构建环境伴生 App（官方 GitHub release）
GABE_URL="https://github.com/godotengine/android-editor-buildenv-app/releases/latest/download/gabe-android.apk"

echo "→ 编辑器 APK: $EDITOR_URL"
curl -fL --retry 2 -o "$OUT_DIR/Godot_v${VERSION}_android_editor.apk" "$EDITOR_URL"

echo "→ GABE APK:   $GABE_URL"
curl -fL --retry 2 -o "$OUT_DIR/gabe-android.apk" "$GABE_URL"

echo
sha256sum "$OUT_DIR/Godot_v${VERSION}_android_editor.apk" "$OUT_DIR/gabe-android.apk"
echo
echo "安装步骤（手机侧）："
echo "  1) 两个 APK 传到手机（dsh-go 里 /sdcard/Download/DSH-Go/ 目录可直接传）"
echo "  2) 允许浏览器/文件管理器安装未知来源应用，逐个安装"
echo "  3) 启动 Godot 编辑器 APK（要求 Android 7.0+，Vulkan 1.0+ 体验最佳）"
echo "  4) 按 device/mcp-addon/INSTALL.md 装 GMWS 插件并 enable"
