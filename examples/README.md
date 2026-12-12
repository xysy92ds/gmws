# 参考工程

`hello-world/` 是 `project_new` 工具**应产出的最小工程形态**（与 `tools.gd` 生成器逐项对齐，
CI 的 schema/生成器断言以它为准）：

| 文件 | 作用 |
|---|---|
| `project.godot` | 工程配置：主场景、图标、`[debug] file_logging/enable_log_file=true`（`logs_tail` 的前提） |
| `main.tscn` | 主场景：根 `Node`（挂 `main.gd`）+ `Label` |
| `main.gd` | 运行时向日志写一行，`run_project` → `logs_tail` 可自证 |
| `icon.svg` | 工程图标 |
| `.gitignore` | 排除 `.godot/` 缓存 |

验证方式（M2 实机后）：手动建一次该工程与本目录 diff，差异仅允许 `uid://` 行（编辑器自动生成的资源 uid）。
