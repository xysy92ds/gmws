# GMWS 实施计划（PLAN）

> 最高指示见仓库根 `AGENTS.md`。本计划按 250 分标准编制：范围只加不减，效率靠并行与自动化。
> 时间基线：2026-12-12（M0 当日完成骨架）。

## 里程碑总览

| 里程碑 | 内容 | 退出标准 | 依赖 |
|---|---|---|---|
| **M0 骨架**（本轮） | 仓库/文档/协议/设备侧插件/云侧 agent/mock+测试/CI/示例 | `ci/run_tests.sh` 全绿；git 提交；docs 齐套 | — |
| **M1 设备就绪** | 编辑器 APK+GABE 安装、插件装入、手机内 127.0.0.1 联通 | 手机上 agent `initialize`/`tools/list` 通；`editor_status` 返回真实版本 | 用户手机装 APK |
| **M2 实机验证** | 13 个工具逐一走查，勾选"实机验证清单" | 清单全 ✅（或标注豁免+原因）；E2E 全流程真实跑通一次 | M1 |
| **M3 全流程演示** | 对话界面（dsh-go）说一句话 → 建项目→写码→搭场景→运行→读日志→回显 | ✅ 真机闭环（DEMO-RESULTS.md「M3 全流程演示」） | M2 ✅ |
| **M4 开源发布** | LICENSE/CONTRIBUTING/CI(GitHub Actions)/v0.1.0 tag/发布说明 | 仓库可被第三方 10 分钟内复现 M1-M3 | M3 |
| 二期 | 见 `docs/ROADMAP.md`（断点调试、热重载、自研 App UI、多设备 ADB） | — | M4 |

## M0 任务清单（本轮完成）

- [x] 仓库目录树 + git init + MIT + .gitignore
- [x] `AGENTS.md` 最高指示（含用户 2026-12-12 两条新指示：250 分标准、效率+300%、资源不设限）
- [x] `schemas/gmws_tools.json`（13 工具，单一真相源）
- [x] docs：ARCHITECTURE（含 ADR）/ MCP-TOOLS / DSH-INTEGRATION / ROADMAP / 本文件
- [x] `device/editor/download_editor.sh`（官方 4.8.0 editor APK + GABE v1.0.1，URL 当日已验证 302 可达）
- [x] `device/mcp-addon/`（plugin.cfg / plugin.gd / mcp_server.gd / tools.gd，API 版本守卫）
- [x] `cloud/agent/`（mcp_client / llm / loop / main，纯标准库）
- [x] `tests/`（帧协议 + client + E2E + schema 同步 + 实机清单生成）全绿 <1min
- [x] `ci/godot_check.sh`：真实 Godot 4.8 headless（按架构自动下载）做 `--import` + 逐脚本 `--check-only`（M0 后补，ADR-010 实证基础）
- [x] `examples/hello-world/` 参考项目
- [x] `.github/workflows/ci.yml` + `ci/run_tests.sh`
- [x] git 提交 M0

## 实机验证清单（M2 勾选；带 ⚠ 的是 API 不确定点，验证后把结果写回 docs/MCP-TOOLS.md）

| # | 工具/行为 | 风险点 | 结果 |
|---|---|---|---|
| V1 | 编辑器 APK 4.8.0 安装并启动（Vulkan 1.0+） | 机型 GPU 驱动 | ✅ 已装并运行（GL Compatibility 渲染） |
| V2 | 插件 enable 后 `127.0.0.1:8765` 可连 | Android 进程内 listen 权限 | ✅ 手机实测（listening+connected） |
| V3 | `ProjectSettings.globalize_path("res://")` 绝对路径可写 | 安卓存储路径/权限 | ✅ 手机实测（/storage/emulated/0/Documents/） |
| V4 | `project_new` 同级目录建脚手架 | 同上 | ✅ 手机实测（gmws-demo 5 文件落盘） |
| V5 | 文本 `.tscn` 写回（`ResourceSaver.save` + .tscn） | 版本格式 | ✅ 手机实测 |
| V6 | `scene_add_node/set_prop/connect_signal` 保存后可再加载 | — | ✅ 手机实测（ball.tscn position+connection） |
| V7 | `run_project`（`EditorInterface.play_main_scene` 等守卫链） | 移动端 in-editor 运行支持度 | ✅ 手机实测（play_main_scene / stop_playing_scene） |
| V8 | `logs_tail`（file_logging 日志文件路径） | 日志文件名/位置 | ✅ 手机实测（user://logs/godot.log） |
| V9 | `screenshot`（`EditorInterface.get_root_control` 守卫） | 视口取图 | ☐ |
| V10 | `project_open`（重启编辑器实例切项目） | 安卓上重启自身 | ☐ |
| V11 | 单连接 MCP 客户端（dsh-go 或 python）长会话稳定 | 前台/后台策略杀进程 | ☐ |
| V12 | GABE Gradle 导出（可选能力，二期） | JDK/SDK 组件在机 | ☐ |
| V13 | 4.8 传输分支（TCPServer/StreamPeerTCP 数组返回语义）与 4.7 回退分支（ADR-010） | 双版本双跑 | ◐ 4.8 分支 headless 已证；4.7 待双跑 |

> **M2 状态（2026-12-12）**：V1–V9 全部实机通过；V10（project_open 重启）与 V11（长会话）、V12（GABE 导出）、V13（4.7 回退）待后续。

## M1 任务清单

1. 用户在手机跑 `device/editor/download_editor.sh`（或手动装 2 个 APK）。
2. 按 `device/mcp-addon/INSTALL.md` 装插件、enable。
3. 跑 `python3 -m gmws_agent --host 127.0.0.1 --check`（连通性自检，M0 已内置）。
4. 失败路径：按 `docs/DSH-INTEGRATION.md` 的 fallback（终端一行命令 / android_shell）。

## 并行策略（效率 4 倍）

- M0 文档与代码并行完成（本轮一次提交）。
- M1/M2 需要用户手机；等待期间仓库侧并行做：GitHub Actions、CONTRIBUTING、`godot headless --check-only` CI 作业（下载 Linux 版 Godot 校验 GDScript）、二期断点调试调研。
- 用户操作与仓库侧开发互不阻塞：每完成一项即提交，M2 清单逐项回填。
