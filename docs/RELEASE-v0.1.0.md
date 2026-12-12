# GMWS v0.1.0（2026-12-12）

首个可用的真机闭环版本：Android 手机上的 Godot 4.8 编辑器可被 MCP Agent 结构化驱动。

## 亮点

- **13 个 MCP 工具**（工程/文件/场景/运行/日志/截图），单一 schema 真相源 + CI 字节同步
- **零 ADB 主线**：Agent 与编辑器同机 127.0.0.1 直连（TCPServer/StreamPeerTCP）
- **真机 M2 全绿**（V1–V9）：运行/停止/日志/截图/建工程/场景三件套全部实测
- **M3 全流程**：写脚本→运行→读日志→截图→停止，一条链闭环（DEMO-RESULTS）
- **跨平台 API 差异已处理**：put_data 返回类型、EditorInterface 取用、stop_playing_scene、get_base_control、日志路径、单连接挤压
- **无真机测试**：29 例 <5s；GDScript 质量门（真实 4.8 headless）；GitHub Actions 双 job

## 安装

见 `docs/M1-PHONE-SETUP.md`（编辑器 APK + 插件 5 文件 + 启用 + `ci/m2_accept.py` 验收）。

## 已知边界（M4/二期）

- 断点调试：DAP 通道已确认（6006/6008），工具未实现（docs/RESEARCH-DEBUG-HOTRELOAD.md）
- 热重载：reload_open_files 不稳定，结构变更需重启（同上）
- 4.7 回退分支未双跑验证；GABE 导出一期未启用
- 自研 App UI 规格已定（docs/UI-SPEC.md），未实现
