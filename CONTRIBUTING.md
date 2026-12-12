# 贡献指南（CONTRIBUTING）

## 快速上手

```sh
git clone <本仓库>
cd godot-mobile-ai-workstation

# 1) 无真机全量测试（<1 分钟）
ci/run_tests.sh

# 2) GDScript 质量门（自动下载 Godot 4.8 headless，按架构）
ci/godot_check.sh

# 3) 真机流程（可选）
#    M1：docs/M1-PHONE-SETUP.md（手机装编辑器+插件）
#    M2：docs/PLAN.md「实机验证清单」V1–V12
```

## 仓库布局（写作用域，别混放）

| 路径 | 职责 |
|---|---|
| `schemas/gmws_tools.json` | 协议单一真相源。**改动必须同步** `device/mcp-addon/addons/gmws_mcp/gmws_tools.json`（字节级一致，CI `test_schema_sync` 校验）与 `docs/MCP-TOOLS.md`。 |
| `device/mcp-addon/` | 编辑器内插件（GDScript）。只在这里碰设备侧。 |
| `cloud/agent/` | 纯标准库 Agent。零第三方依赖是红线（ADR-005）。 |
| `tests/` | 无真机测试。新增工具 → 同步 mock（`tests/mock_editor.py`）与 E2E 脚本。 |
| `docs/` | PLAN（里程碑/实机清单）/ ARCHITECTURE（ADR）/ MCP-TOOLS / ROADMAP。决策先写 ADR 再写码。 |

## 风格

- GDScript：制表符缩进、类型标注（`var x: String`）、外部 API 调用必须版本守卫（ADR-009，参考 `tools.gd`）。
- Python：标准库 only、类型标注、docstring（中文注释可）。
- 提交信息：`fix(device): …` / `docs(demo): …` 风格，动词+范围。

## 版本政策

- Godot 钉 4.8.x（ADR-001）；4.7 回退靠设备侧的版本自适应传输（ADR-010）。
- 引擎大版本升级：先双跑（4.8 与新版本各一实例）→ 跑 `ci/godot_check.sh`（改 `GMWS_GODOT_VERSION`）→ 全绿再切默认。
- 实机不确定点：写进 `docs/PLAN.md` 的 V 清单（`[ ]` 未验），验证后回填结果，不留口头承诺。

## 外部资源（License 已核对）

| 资源 | License | 说明 |
|---|---|---|
| Godot 引擎 / 编辑器 APK / GABE | MIT（引擎） | 下载脚本 `device/editor/download_editor.sh`，URL 官方 |
| Python 标准库 | PSF | Agent 侧零外部依赖 |

## 提交前自查

1. `ci/run_tests.sh` 全绿
2. `ci/godot_check.sh` 全绿（动了 device/ 时）
3. schema 改动三处同步（根 / addon / 文档）
4. 新增"实机验证项"已进 PLAN.md 清单
