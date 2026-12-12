# M1 手机侧傻瓜安装清单（Godot 4.8 编辑器 + GMWS MCP）

> 目标：在你手机上装好 Godot 4.8 Android 编辑器，并把 GMWS MCP 插件接进去，让 dsh-go 里的 Agent 能驱动这个编辑器。
> 全程零 ADB、零命令行依赖，跟着勾选走即可。每步一句话 + 关键命令。

## 0. 开始前先确认（1 分钟）

- 手机系统 **Android 7.0（API 24）及以上**；有 **Vulkan 1.0** 的机型体验最佳。
- 预留 **≥ 700MB** 存储（编辑器 APK 约 607MB，装完还要解压）。
- 两个 APK 已就绪在 `/sdcard/Download/DSH-Go/`：
  - `godot-4.8-android-editor.apk`（必需，约 607MB）
  - `gabe-android.apk`（可选，GABE=Gradle 构建环境，二期做导出才用到，M1 不装也行）
- 说明：Android 版编辑器 **不支持 C#**，以 GDScript 为主——和 GMWS 项目一致，正常现象。

## 1. 允许「未知来源」应用安装

- 系统设置 → 安全（或应用管理）→ 打开 **允许来自未知来源的应用安装 / 安装未知应用**，并对你用来点 APK 的应用（dsh-go / 文件管理器）授权一次。

## 2. 安装 Godot 编辑器 APK（必需）

- 在 dsh-go 里打开 `godot-4.8-android-editor.apk`（约 607MB），点「安装」，允许未知来源，等安装完成。
- 关键路径：`/sdcard/Download/DSH-Go/godot-4.8-android-editor.apk`
- 装完桌面会出现 **Godot** 图标，先不用点，下一步再说。

## 3. 安装 GABE APK（可选，二期导出才用）

- M1 不做导出，可跳过；要装就同样点「安装」`gabe-android.apk`。
- 关键路径：`/sdcard/Download/DSH-Go/gabe-android.apk`

## 4. 启动编辑器，新建或打开一个工程（记下位置）

- 点桌面 **Godot** 图标 → 打开工程管理 → **新建**（或导入一个已有 `.godot` 工程）到一个目录，比如 `/sdcard/Download/DSH-Go/demo-project/`。
- **记住这个工程目录路径**，下一步要把插件放进去。新建时语言选 GDScript（默认即可）。

## 5. 装插件（推荐一键，幂等）

**方式 A（一键，推荐）**：工程目录一条命令，自动复制插件 + 启用 + 开文件日志：

```sh
cd <仓库根>
bin/gmws-install.sh /sdcard/Documents/我的创世神
# 自动搜索工程（省参数）：bin/gmws-install.sh
```

跑完唯一要你做的就是**打开/重启编辑器进入该工程**，看到 `[gmws-mcp] listening on 127.0.0.1:8765` 即成功。以后换工程/更新插件重复跑同一条命令即可。

**方式 B（手动，备选）**：把 `device/mcp-addon/addons/gmws_mcp/` 的 5 个文件拷到 `<工程目录>/addons/gmws_mcp/`，再在编辑器 `Project → Settings → General → Add-ons` 勾选。

## 6. 在编辑器里启用插件

- 编辑器菜单 **Project → Settings → 左侧 General → Add-ons → 勾选 GMWS MCP**，弹窗点确认启用。

## 7. 看日志确认成功

- 编辑器底部输出（Console）出现这一行就是成功：
  `[gmws-mcp] listening on 127.0.0.1:8765`

## 8. 连通自检（同机终端）

- 在 dsh-go 的终端 / 同机终端里跑：
  `cd cloud/agent && python3 -m gmws_agent --check`
- M2 实机验收（V7 运行/停止、V8 日志、V9 截图，一条命令）：
  `cd <仓库根> && PYTHONPATH=cloud/agent python3 ci/m2_accept.py`
- 跑任务示例：`cd cloud/agent && python3 -m gmws_agent "做一个会跳的小球"`。

## 故障排查

- **端口被占用 / 冲突**：换端口 `GMWS_MCP_PORT=18765`（Agent 端同步用 `--port 18765`）；或改 `plugin.gd` 里的 `DEFAULT_PORT`。
- **APK 装不上 / 卡安装**：先查 Android 版本是否 7.0+，存储是否够（≥700MB）；仍不行就重新下 APK 再装。
- **第 7 步看不到 listening 行**：确认插件已勾选且工程已保存；再看是否端口被别的进程占了（见上条）。
- **C# 报错 / 不可用**：正常，安卓编辑器不支持 C#，改用 GDScript。

## 附：APK 位置与校验

| 文件 | 路径 | 大小 | 用途 |
| --- | --- | --- | --- |
| Godot 4.8 编辑器 | `/sdcard/Download/DSH-Go/godot-4.8-android-editor.apk` | 627,086,184 B（≈607MB / 599MiB） | M1 必需 |
| GABE | `/sdcard/Download/DSH-Go/gabe-android.apk` | 9,657,505 B（≈9.3MB） | 二期导出可选 |

## 就绪汇报（2026-12-12 预置）

两个 APK 已预置到 `/sdcard/Download/DSH-Go/`，均通过「ZIP/APK 完整性」校验（`zipfile.testzip()` 无坏块、含 `AndroidManifest.xml`）。sha256：

```
00ca2ea2ba75153bc5177f1a5fb662eacdc58dfab94981d3b712a285dfe08149  godot-4.8-android-editor.apk
c8f28b4bd6eb4aca8273a347816af6febd6b49f6311ffebde051a6f5059d2262  gabe-android.apk
```

- 本地校验命令：`sha256sum /sdcard/Download/DSH-Go/godot-4.8-android-editor.apk`（应与上表一致）。
- 来源：编辑器 `downloads.godotengine.org`（version=4.8 stable，302 → godot-releases 对象存储）；GABE `github.com/godotengine/android-editor-buildenv-app`（latest）。
- 说明：编辑器 APK 首次下载在 51% 处瞬断，用 `curl -C -` 续传补齐，最终完整 627,086,184 B、exit 0。

## 本次已替用户预置（2026-12-12）

- 工程目录：`/sdcard/Documents/我的创世神/`（config/name 一致，引擎特性 4.8，已确认）
- 插件位置：`/sdcard/Documents/我的创世神/addons/gmws_mcp/`（5 个文件全部到位，与仓库版本 md5 逐字节一致）
- 代码状态：对应提交 `3eb58df`（真实 Godot 4.8 headless 校验全绿）
- 用户侧只剩两步：编辑器里启用插件 → 看 `[gmws-mcp] listening on 127.0.0.1:8765`
