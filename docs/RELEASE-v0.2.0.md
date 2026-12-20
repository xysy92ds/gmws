# GMWS v0.2.0 —— 「AI 端到端验收游戏」版本（2026-12-20）

回应《我的创世神》实战反馈（`/sdcard/Download/DSH-Go/GMWS插件反馈_我的创世神.md`）的全部 A/B/C 类问题。
设计取舍与 7 个反问回答见 [RUNTIME-BRIDGE.md](RUNTIME-BRIDGE.md)。工具数 20 → **35**。

## 新增：运行时调试桥（GMWSRuntime autoload · 游戏内 8766）

- `runtime_screenshot`：真机**游戏画面**（默认存 `res://.gmws/shots/` 返回路径；crop/scale/quality/inline 可选）
- `input_tap` / `input_swipe` / `input_key`：触控/滑动/按键/动作注入，回执已送达（ScreenTouch + 模拟鼠标；action 显式 pressed 可保持）
- `runtime_tree` / `runtime_get` / `runtime_set` / `runtime_call` / `runtime_eval`：运行时节点树、属性/脚本变量（HP/分数/状态）、方法、表达式
- `runtime_perf`：FPS 均/最小/最大、帧时间、内存、节点/对象、draw calls、显存（3 秒滚动采样）
- `runtime_status` + `run_status`：游戏是否在跑、跑的哪个场景、run_id、runtime 是否连上、本次日志错误数

## 新增：同步与运行可靠性

- `editor_reload`：扫描→重载打开场景→重载脚本→再扫描（修「外部 rsync 后跑旧场景/旧脚本」）；`run_project` 前自动做
- `run_project`：校验主场景 + 返回 `run_id`/`main_scene`
- `logs_tail`：默认只读**本次运行**（`run_id="last"`），`errors_only`/`since_s`/`max_bytes`/`run_id="all"`
- `file_write_batch`、`project_sync(zip)`：批量文本 / 整工程 zip 同步（跳 `.godot/`、可选保留 `addons/`），自动 reload
- `file_list`：`glob`、`with_meta`（size/mtime）
- `asset_import`：支持**目录递归导入**与 `res://` 源

## 新增：多客户端与前台提示

- 编辑器 MCP 服务支持多客户端（≤12 并发连接，独立收发，不再互踢）；运行时桥内部串行队列
- `bin/gmws-status.sh` / `ci/gmws_call.py`：识别「端口开着但无响应 = Android 后台暂停」，给出切前台/唤醒指令；`gmws-ensure` 规则写进 Skill
- 安装脚本写入 `[autoload] GMWSRuntime`；one-click 安装幂等

## 验证状态

- ✅ 本地真 Godot 4.8 headless：runtime 11 工具、输入注入（tap/key/swipe/action 轮询）、perf、tree/get/set/call/eval（截图按预期 headless 失败）
- ✅ 全量 Python 测试 + GDScript check-only 全绿
- ⏳ 待真机：编辑器→运行时代理、游戏截图、`run_status`、多客户端（重启编辑器 + 安装 autoload 后验证）

## 升级

```sh
bin/gmws-install.sh /sdcard/Documents/我的创世神   # 写 autoload + 复制新插件
# 重启 Godot 编辑器 → bash bin/gmws-status.sh（tools=35）
```
