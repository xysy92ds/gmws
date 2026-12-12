# 设备侧 · 编辑器打包

官方 Android 编辑器（Godot 4.8.0）+ GABE（Gradle 构建环境）下载脚本：`download_editor.sh`。

- 编辑器 APK：`downloads.godotengine.org`（302 → godot-releases 对象存储；`version=4.8` 与 `4.7.2` 端点均已验证，对象实际可取）。**4.8-stable 编辑器 APK 约 607MB**，手机下载/传输请预留流量与存储。
- GABE APK：官方 GitHub `godotengine/android-editor-buildenv-app`（当前 v1.0.1）。
- 回退版本：`./download_editor.sh 4.7.2`。
- C# 在 Android 编辑器不可用（官方标注），GDScript 为主——与本项目一致。

装完编辑器后按 `../mcp-addon/INSTALL.md` 接入 GMWS 插件。
