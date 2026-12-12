# 导出 APK（GABE）—— 半自动路径

当前 MCP **不直接**提供 `export_project`：Android 编辑器的导出走 GABE（Gradle 构建环境）的 UI 流程，插件 API 没有稳定的导出入口（4.8 文档未公开）。诚实路径：

## 手动导出（真机）

1. 装 GABE（`/sdcard/Download/DSH-Go/gabe-android.apk`，已预置）。
2. 编辑器 `Project → Export` → 添加 Android preset（首次会提示装导出模板）→ `Export Project` → 选 AAB/APK → GABE 接管 Gradle 构建 → 产物在工程 `build/` 或下载目录。
3. 装到手机：文件管理器点击 APK 安装。

## 半自动（MCP 能帮的部分）

- `file_list` / `scene_inspect` 自检工程完整性；
- `run_project` + `logs_tail(level="error")` 先确保无脚本错误（导出前必过）；
- 导出 preset 文件 `export_presets.cfg` 可由 Agent 用 `file_write` 生成（模板见 Godot 文档），但 **Gradle 构建本身仍需 GABE UI 触发**。

## 路线图（R4）

- 等 Godot 暴露 `EditorInterface` 导出 API 或 GABE 提供 CLI/Intent 后，再补 `export_project` 工具；届时工具语义：`{preset, out, format:"apk"|"aab"}` → `{path, size}`。
