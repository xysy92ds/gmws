# 二期路线（ROADMAP）

> 一期 = M0–M4（docs/PLAN.md）。以下按"灵动、简洁、内容丰富的操作方案"（AGENTS.md B6）排序。

## R1 自研 App（载体 B）—— 灵动、简洁、内容丰富

- 单对话入口；消息流内嵌**过程可视化**：步骤条（steps）、日志 tail 卡片、截图缩略流、可折叠工具详情。
- 复用 GMWS MCP 协议（设备侧零改动）；Agent 循环用 cloud/agent 同源逻辑（Kotlin/Rust 重写或内嵌 Python 引擎，二选一，届时 ADR 记录）。
- 触控优化层（官方编辑器 UI 未触控适配）：手势缩放场景视口、节点树点选、属性面板快捷改值。

## R2 断点调试（替代二期日志级调试）

> 技术路径与端口/API 实证见 [RESEARCH-DEBUG-HOTRELOAD.md](RESEARCH-DEBUG-HOTRELOAD.md)：断点/单步/变量走编辑器内置 **DAP**（不用编辑器插件 API）。

- 走 Godot 远程调试端口（6007–6009）：运行实例向编辑器回连；MCP 增 `breakpoint_set/clear`、`debug_continue/step`、`variables_at` 工具。
- 风险：移动端远程调试支持度需实机验证（新 V 清单项）。

## R3 热重载与增量

> 机制与边界见 [RESEARCH-DEBUG-HOTRELOAD.md](RESEARCH-DEBUG-HOTRELOAD.md)：Synchronize Script Changes + reload_open_files（4.7 已知不稳定），结构变更需重启。

- 脚本改动后不重启游戏：编辑器"Reload" 机制 + 游戏内 `Engine.get_singleton` 注入；MCP 增 `script_reload` 工具。

## R4 多设备（ADB 可选能力，非主线）

- `adb forward`/网络 ADB 部署到第二台手机或模拟器；GABE 导出 AAB/APK（V12 已列）。
- 仍保持"主线零 ADB"（ADR-002 不变）。

## R5 性能与稳定

- 编辑器内存画像（手机侧）；大场景分批写盘；MCP 服务心跳与断线重连（单连接 ADR-004 的升级：多路复用）。
- GABE 云端构建（CI 触发，产物回推手机）。

## R6 生态

- 官方 MCP SDK 自定义 TCP transport 落地后，客户端换官方实现（协议语义不变，ADR-003 预留）。
- 模板市场：`project_new` 支持 `template` 参数（2D 平台 / UI 表单 / 3D 演示）。
- 多 LLM 对比跑分（同一任务三模型各跑，日志归档，选默认模型）。

## 迁移策略

- Godot 大版本升级：先双跑（4.8 与新版各一实例）→ 守卫 API 探测表（ADR-009 脚本化）→ 切默认。
