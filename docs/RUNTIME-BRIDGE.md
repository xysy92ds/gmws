# 运行时调试桥（GMWSRuntime · v0.2）

> 回答反馈里的 7 个问题 + 说明设计取舍。核心结论：**GMWS 定位 = AI 端到端验收游戏**；
> 编辑器自动化是底座，运行时桥（截图/输入/状态/性能）是第一优先级。

## 一、反馈问题逐条回应

| # | 问题 | 结论 |
|---|---|---|
| 1 | 定位：编辑器自动化 还是 AI 端到端验收？ | **端到端验收**。编辑器侧工具保留；验收能力（游戏截图、输入注入、运行时观测、性能、run 校验）作为 v0.2 主线。 |
| 2 | 运行中的游戏是独立 Activity 吗？插件能拿调试会话的视口吗？ | 是，Android 编辑器 Play 起的是游戏独立窗口/进程。Godot 4.8 没有公开 API 能从编辑器调试会话里拉游戏视口纹理（DAP 也没有截图）；桌面有 Embed Game，Android 编辑器不提供。→ **用 GMWSRuntime autoload 桥**（游戏进程内 127.0.0.1:8766），编辑器插件代理转发；不依赖内嵌运行。 |
| 3 | 能否让 DSH 调 MCP 前自动把 Godot 带回前台？ | 协议层做不到（Android 暂停后台 Activity，是系统行为）。**两侧配合**：① 客户端/状态脚本识别「端口开着但无响应 = 后台暂停」，给出可操作提示并建议 `mcp__phone__open(app='org.godotengine.editor.v4')` 拉回前台；② Skill / AI-QUICKSTART 把「调用前先 ensure 前台」写成硬规则（`bin/gmws-status.sh` 会直接告诉你）。 |
| 4 | 接受注入 GMWSRuntime autoload 吗？ | **接受，且已实现**（`addons/gmws_mcp/runtime.gd`）。安装脚本自动写 `[autoload]`。接口就是反馈里列的：截图/输入/树/属性读写/调用/求值/性能/日志。仅本机回环；可 `[gmws] runtime/enabled=false` 关闭。 |
| 5 | 日志 run_id、默认只读本次？ | **是**。`run_project` 返回 `run_id` 并记录起点；`logs_tail` 默认 `run_id="last"` = 本次运行的最新日志（优先含 `OpenGL API` 的游戏日志），支持 `errors_only` / `since_s` / `max_bytes` / `run_id="all"`。 |
| 6 | 后台/无界面运行/离机校验？ | 短期不做「编辑器后台常驻」（要原生前台服务，超出插件范围）。**替代**：游戏逻辑可在桌面 headless 跑（`examples/catch-game` 已 headless 验证；runtime 桥 headless 也可用，除截图外）。editor 侧仍必须前台。 |
| 7 | 多代理多连接/排队？ | **已支持多客户端**（`MAX_CLIENTS=12`，每个连接独立收发，不再互踢）。运行时桥内部用**串行队列**执行（带 await 的输入动作不会交叉）。建议多代理可并发调用，但写操作仍需约定由 Lead 串行。 |

## 二、架构

```
编辑器进程 (org.godotengine.editor.v4)
  ├─ 8765  GMWS MCP 服务（mcp_server.gd，多客户端）
  │     └─ tools.gd：editor 工具 + runtime_*/input_* 代理 ──TCP──▶ 游戏进程 8766
  └─ EditorInterface：扫描/重载/运行/截图(编辑器视口)

游戏进程（Play 起的独立窗口，同 app 包）
  └─ GMWSRuntime autoload（runtime.gd）
        ├─ 127.0.0.1:8766  MCP 子集（runtime_status/screenshot/perf/tree/get/set/call/eval）
        ├─ 输入注入：Input.parse_input_event（ScreenTouch/Drag/Key/Action）
        └─ 截图：get_viewport().get_texture().get_image() → PNG/JPEG
```

- **为什么不像编辑器那样由 agent 直连游戏 8766？** 可以直连（`ci/gmws_call.py --port 8766 runtime_status`），但插件代理让 agent 只面对一个 8765 入口，Skill/工具表统一。
- **截图路径**：默认存 `res://.gmws/shots/shot-<ts>.png`（= 手机 `/sdcard/Documents/<工程>/.gmws/shots/`），agent 用 `file_read`/`photo` 直接看；`inline=true` 才回 base64（默认关，省 token）。支持 `crop=[x,y,w,h]`（图像像素）、`scale`(0.05–1)、`quality`(>0 → JPEG)。
- **输入坐标**：默认 `space="logical"`（游戏设计分辨率，如 360×640），内部用 `get_viewport().get_final_transform()` 映射到窗口像素；`space="window"` 用屏幕像素。回执 = 事件已通过 `Input.parse_input_event` 进入引擎输入管线（同时产生 ScreenTouch 与模拟鼠标事件，触控/鼠标两套 `_input` 都收到）。
- **运行时观测**：`runtime_tree`（含代码动态创建的节点）、`runtime_get`（无 property 时列出全部**脚本变量**——HP/分数/状态——+ 常用属性）、`runtime_set`（Vector2 支持 `{x,y}`/`[x,y]`）、`runtime_call`、`runtime_eval`（GDScript 表达式，base=当前场景根）。
- **性能**：`runtime_perf` 返回 FPS（当前/均值/最小/最大）、process/physics 帧时间、内存、节点/对象/资源数、draw calls、primitives、显存——基于最近 ~3 秒滚动采样，用于回答「卡不卡、卡在哪」。
- **run 校验**：`run_project` 先 `editor_reload`（scan→重载打开场景→重载脚本→再 scan，修外部同步后跑旧场景），校验主场景存在，返回 `run_id` + `main_scene`；`run_status` 汇总 playing/scene/run_id/runtime 连接/本次日志错误数。

## 三、真机/本地验证状态

| 项 | 状态 |
|---|---|
| runtime.gd 在真实 Godot 4.8 headless 游戏内：11 工具（status/tree/get/set/call/eval/perf/tap/key/swipe） | ✅ 已验证（`/tmp/rt_test`，截图 headless 按预期失败） |
| 输入注入送达：tap → touch+mouse 各一对；key 74 down/up；swipe → 10 drag + up | ✅ 已验证（游戏 `_input` 收到） |
| 编辑器→游戏代理（8765→8766）、run_project/run_status、真机截图 | ⏳ 待真机（重启编辑器后） |
| 多客户端（8765） | ✅ 代码就绪，待真机复验 |

## 四、真机升级步骤（一次性）

```sh
cd /root/workspace/godot-mobile-ai-workstation
bin/gmws-install.sh /sdcard/Documents/我的创世神   # 复制插件(含 runtime.gd) + 写 autoload + 开日志
# 然后重启 Godot 编辑器（关闭再打开工程）
bash bin/gmws-status.sh                            # 应显示 tools=35
# 跑游戏后：
PYTHONPATH=cloud/agent python3 ci/gmws_call.py runtime_status
PYTHONPATH=cloud/agent python3 ci/gmws_call.py runtime_screenshot --args '{"scale":0.5}'
```

## 五、已知边界

- 截图必须等首帧渲染后（`runtime_screenshot` 失败提示「等一帧再试」）。
- 外部同步后 `project.godot` 的 `[autoload]`/主场景变更需重开工程（编辑器不重读 project.godot）；脚本/场景/资源由 `editor_reload` + `run_project` 自动处理。
- `runtime_eval` 用 Godot `Expression`（无赋值/语句块，复杂逻辑用 `runtime_call`）。
- 编辑器后台暂停是 Android 系统行为，插件无解；只能前端唤醒 + 明确提示。
- 输入注入是「合成事件」，不经过真实触摸屏驱动；依赖 `_input`/`_unhandled_input`/UI 的路径都覆盖，读 `Input.get_*` 轮询的键鼠也覆盖（key/action 事件会更新 Input 状态）。
