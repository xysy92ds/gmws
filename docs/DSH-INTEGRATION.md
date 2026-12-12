# dsh-go 接入（对话载体 A）

dsh-go 自带：对话界面、LLM 密钥管理、Agent 循环（工具调用）、本机 Linux 引擎（与 Godot 编辑器同机同网络命名空间，`127.0.0.1` 直通）。缺的只有"把 GMWS MCP 服务挂进 Agent 的工具表"。

## 接入路径（按优先级）

1. **原生 MCP 挂载（首选）**：若 dsh-go/DSH 支持自定义 MCP 服务器配置（引擎侧 "Configured MCP server"），把
   `gmws-mcp` 配为 TCP 端点 `127.0.0.1:8765`（帧=长度前缀 JSON-RPC2.0，见 MCP-TOOLS.md §1）。
   验证任务 M1-T3：在 dsh-go 里让 Agent 调一次 `editor_status`。
2. **终端一行命令（兜底，M0 已可用）**：dsh-go 对话终端里直接跑
   `python3 -m gmws_agent --host 127.0.0.1 "做一个会跳的小球"`（cloud/agent 纯标准库，无安装步骤）。
3. **HTTP 薄桥（可选扩展）**：设备侧加 `GMWS_HTTP=1` 起一个 `http.server` 薄壳（POST /rpc 透传帧内容），让只能用 HTTP 的载体接进来。二期做，协议不变。

## 载体独立性（不绑定 dsh）

本仓库交付的是**协议 + 工具链**，对话载体可自由替换；dsh 只是当前默认载体之一：

| 载体 | 需要什么 | 适用 |
|---|---|---|
| dsh-go（默认） | 手机装 dsh-go + 本仓库 | 手机全流程，零代码 |
| 自研 App | 复用 MCP 协议（docs/MCP-TOOLS.md） | 二期 R1（docs/UI-SPEC.md） |
| PC / CI / 网页 | `cloud/agent` 或任意 MCP 客户端连 `127.0.0.1`/手机 IP | 桌面开发、自动化测试 |

插件安装也与载体无关：`bin/gmws-install.sh <工程>` 在手机和 PC 上都能跑（PC 上指向工程目录即可）。

## 边界声明

- dsh-go 是**载体**，不属于本开源仓库。仓库交付工具链；dsh-go/自研 App/网页 三载体同协议，互不锁死（ADR-006）。
- 官方提示（Godot 下载页）：Android 编辑器 UI 未触控适配、建议外接键盘——**Agent 不点 UI，只调 API，不受影响**；人直接操作编辑器时二期做触控层。
