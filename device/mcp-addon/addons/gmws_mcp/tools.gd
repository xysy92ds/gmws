@tool
class_name GmwsTools
extends RefCounted
## GMWS 13 个工具的 GDScript 实现（Godot 4.8 移动编辑器内运行）。
## 结果约定：{"ok":true,"text":String, "extra":Array?(base64 等)} 或 {"ok":false,"error":String}。
## 所有外部编辑器 API 带版本守卫（ADR-009）；实机不确定点见 docs/PLAN.md V3–V10。

const SCHEMA_PATH := "res://addons/gmws_mcp/gmws_tools.json"

var _mcp_port := 8765
var _start_ms := 0
var _game_running := false


func configure(port: int, start_ms: int) -> void:
	_mcp_port = port
	_start_ms = start_ms


# ---------- schema ----------

func schemas() -> Array:
	var f := FileAccess.open(SCHEMA_PATH, FileAccess.READ)
	if f:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY:
			parsed = (parsed as Dictionary).get("tools")
		f.close()
		if typeof(parsed) == TYPE_ARRAY:
			return parsed
	push_warning("[gmws-mcp] %s 缺失/损坏，使用内嵌最小表" % SCHEMA_PATH)
	return _fallback_schemas()


func _fallback_schemas() -> Array:
	var names := ["editor_status", "project_new", "project_open", "file_read", "file_write",
		"scene_new", "scene_add_node", "scene_set_prop", "scene_connect_signal",
		"run_project", "stop_project", "logs_tail", "screenshot"]
	var out: Array = []
	for n in names:
		out.append({"name": n, "description": "GMWS tool %s (schema file missing)" % n,
			"inputSchema": {"type": "object", "properties": {}}})
	return out


# ---------- dispatch ----------

## MCP tools/call 分发入口。函数名避开 Object.call（4.x 内置方法）→ invoke（ADR-009）。
func invoke(name: String, args: Variant) -> Dictionary:
	if typeof(args) != TYPE_DICTIONARY:
		args = {}
	var a: Dictionary = args
	match name:
		"editor_status":
			return _editor_status()
		"project_new":
			return _project_new(a)
		"project_open":
			return _project_open(a)
		"file_read":
			return _file_read(a)
		"file_write":
			return _file_write(a)
		"scene_new":
			return _scene_new(a)
		"scene_add_node":
			return _scene_add_node(a)
		"scene_set_prop":
			return _scene_set_prop(a)
		"scene_connect_signal":
			return _scene_connect_signal(a)
		"run_project":
			return _run_project()
		"stop_project":
			return _stop_project()
		"logs_tail":
			return _logs_tail(a)
		"screenshot":
			return _screenshot(a)
		"asset_import":
			return _asset_import(a)
		"file_delete":
			return _file_delete(a)
		"scene_remove_node":
			return _scene_remove_node(a)
		"scene_inspect":
			return _scene_inspect(a)
		"file_list":
			return _file_list(a)
		"resource_create":
			return _resource_create(a)
		"resource_set":
			return _resource_set(a)
		_:
			return _fail("unknown tool: %s" % name)


# ---------- 公共小工具 ----------

func _fail(s: String) -> Dictionary:
	return {"ok": false, "error": s}


func _ok(s: String) -> Dictionary:
	return {"ok": true, "text": s}


func _editor() -> Object:
	# 4.8 起 EditorInterface.get_editor_interface() 已删除（ADR-009）；
	# 且 M2 实机发现 `as EditorInterface` 强转触发 VM opcode 31 内部错误
	# （4.8 里 EditorInterface 解析为编辑器单例而非普通类）→ 改返回 Object，动态调用。
	return Engine.get_singleton("EditorInterface")


func _project_root_abs() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/")


func _res_abs(p: String) -> String:
	if p.begins_with("res://"):
		return ProjectSettings.globalize_path(p)
	if p.begins_with("/"):
		return p  # 绝对路径直通（E2E 发现：曾拼接到工程根导致打不开）
	return _project_root_abs().path_join(p)


func _to_res(ab: String) -> String:
	var root := _project_root_abs()
	if ab.begins_with(root):
		return "res://" + ab.trim_prefix(root).trim_prefix("/")
	return ab


func _valid_dir_name(s: String) -> bool:
	if s == "":
		return false
	const ALLOWED := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"
	for c in s:
		# 4.8 起 String 无 is_ascii_alnum/lowercase_alpha（ADR-009 实证）→ 白名单字符集，跨版本稳定
		if not ALLOWED.contains(c):
			return false
	return true


func _base_no_ext(s: String) -> String:
	var i := s.rfind(".")
	return s.substr(0, i) if i > 0 else s


# ---------- 工具实现 ----------

func _editor_status() -> Dictionary:
	var v = Engine.get_version_info()
	# 4.8 里返回 Dictionary（不是 Version 对象）；"string" 键形如 4.8.0.stable.official.xxxx
	var vs := str(v.get("string", "?")) if typeof(v) == TYPE_DICTIONARY else str(v)
	var r := _ok("godot=%s project=%s mcp=tcp://127.0.0.1:%d uptime=%.1fs running=%s" % [
		vs,
		str(ProjectSettings.get_setting("application/config/name", "")) if str(ProjectSettings.get_setting("application/config/name", "")) != "" else "?",
		_mcp_port,
		(Time.get_ticks_msec() - _start_ms) / 1000.0,
		str(_game_running)])
	r["detail"] = {
		"godot_version": vs,
		"project_name": str(ProjectSettings.get_setting("application/config/name", "")) if str(ProjectSettings.get_setting("application/config/name", "")) != "" else "?",
		"project_dir": _project_root_abs(),
		"mcp_port": _mcp_port,
		"uptime_s": (Time.get_ticks_msec() - _start_ms) / 1000.0,
		"running": _game_running,
	}
	return r


func _project_new(a: Dictionary) -> Dictionary:
	var name := str(a.get("name", ""))
	if not _valid_dir_name(name):
		return _fail("project_new: name 缺失或含非法字符（仅字母/数字/_/-）")
	var title := str(a.get("title", name))
	var root := _project_root_abs().get_base_dir()
	if root == "" or root == "/":
		return _fail("project_new: 无法解析编辑器工程根目录（V3）")
	var pdir := root.path_join(name)
	if not DirAccess.dir_exists_absolute(pdir):
		var err := DirAccess.make_dir_recursive_absolute(pdir)
		if err != OK:
			return _fail("project_new: 建目录失败 %s (err %d)" % [pdir, err])
	var template := str(a.get("template", "basic"))
	var files := _template_files(template, title)
	var written: Array = []
	for item in files:
		var ab := pdir.path_join(str(item[0]))
		var f := FileAccess.open(ab, FileAccess.WRITE)
		if f == null:
			return _fail("project_new: 写 %s 失败（V4）" % ab)
		f.store_string(str(item[1]))
		f.close()
		written.append(str(item[0]))
	var r := _ok("project \"%s\" created at %s (%d files)" % [name, pdir, written.size()])
	r["detail"] = {"project_dir": pdir, "files": written}
	return r


func _project_open(a: Dictionary) -> Dictionary:
	var name := str(a.get("name", ""))
	var root := _project_root_abs().get_base_dir()
	var pdir := (root.path_join(name)) if root != "" else name
	if not DirAccess.dir_exists_absolute(pdir.path_join("project.godot")):
		return _fail("project_open: 项目 %s 不存在（先 project_new）" % pdir)
	# 重启编辑器实例加载该工程（V10：安卓上可行性待实机确认；失败不崩溃）
	var exe := OS.get_executable_path()
	var output: Array = []
	var rc := OS.execute(exe, PackedStringArray(["--editor", "--path", pdir]), output, false)
	if rc != 0:
		return _fail("project_open: 自动重启失败 (rc %d)，请手动在编辑器中打开 %s（V10）" % [rc, pdir])
	return _ok("editor restarted with project %s" % pdir)


func _file_read(a: Dictionary) -> Dictionary:
	var p := str(a.get("path", ""))
	if p == "":
		return _fail("file_read: 缺 path")
	var ab := _res_abs(p)
	var f := FileAccess.open(ab, FileAccess.READ)
	if f == null:
		return _fail("file_read: 打不开 %s" % ab)
	var buf: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var txt := buf.get_string_from_utf8()
	if txt.contains("\uFFFD"):
		var r := _ok("%s: binary (%d bytes) -> base64" % [ab, buf.size()])
		r["detail"] = {"base64": Marshalls.raw_to_base64(buf)}
		return r
	return _ok(txt)


func _file_write(a: Dictionary) -> Dictionary:
	var p := str(a.get("path", ""))
	var content := str(a.get("content", ""))
	if p == "":
		return _fail("file_write: 缺 path")
	var ab := _res_abs(p)
	if bool(a.get("create_dirs", true)):
		DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
	var f := FileAccess.open(ab, FileAccess.WRITE)
	if f == null:
		return _fail("file_write: 打不开 %s（权限/路径，V3）" % ab)
	f.store_string(content)
	f.close()
	return _ok("wrote %d bytes to %s" % [content.length(), _to_res(ab)])


func _scene_new(a: Dictionary) -> Dictionary:
	var name := str(a.get("name", ""))
	if not name.ends_with(".tscn"):
		name += ".tscn"
	if name.get_base_dir() == "":
		name = "res://" + name
	var root_type := str(a.get("root_type", "Node"))
	var ab := _res_abs(name)
	DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
	var root_name := _base_no_ext(ab.get_file())
	var content := "[gd_scene format=3]\n\n[node name=\"%s\" type=\"%s\"]\n" % [root_name, root_type]
	var f := FileAccess.open(ab, FileAccess.WRITE)
	if f == null:
		return _fail("scene_new: 写 %s 失败" % ab)
	f.store_string(content)
	f.close()
	return _ok("created %s (root %s)" % [_to_res(ab), root_type])


func _load_scene(ab: String) -> PackedScene:
	# CACHE_MODE_IGNORE：同名场景刚被本工具写盘后，绕过 ResourceLoader 缓存读新内容（E2E 发现）
	var ps: PackedScene = ResourceLoader.load(ab, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	if ps == null:
		push_warning("[gmws-mcp] load(%s) 失败" % ab)
	return ps


func _save_scene(root: Node, ab: String) -> int:
	var out := PackedScene.new()
	out.pack(root)
	# 原子写（M2 实机噪音修复）：先写同目录临时 .tscn，再原子重命名到目标，
	# 避免编辑器后台扫描撞上半成品文件（曾出现 "res://xxx.tscn:1 Parse Error" 噪音）
	var tmp := ab.get_basename() + ".gmws_tmp.tscn"
	var err := ResourceSaver.save(out, tmp)
	if err == OK:
		err = DirAccess.rename_absolute(tmp, ab)
		if err != OK and FileAccess.file_exists(tmp):
			DirAccess.remove_absolute(tmp)
	root.free()
	return err


func _scene_add_node(a: Dictionary) -> Dictionary:
	var ab := _res_abs(str(a.get("scene", "")))
	var nname := str(a.get("node_name", ""))
	var ntype := str(a.get("node_type", "Node"))
	var parent_path := str(a.get("parent", ""))
	if nname == "":
		return _fail("scene_add_node: 缺 node_name")
	var ps := _load_scene(ab)
	if ps == null:
		return _fail("scene_add_node: 场景加载失败 %s" % _to_res(ab))
	var root := ps.instantiate()
	var par: Node = root
	if parent_path != "":
		par = root.get_node(parent_path)
		if par == null:
			root.free()
			return _fail("scene_add_node: 父节点不存在 %s" % parent_path)
	var obj: Object = ClassDB.instantiate(ntype)
	if obj == null or (obj as Node) == null:
		root.free()
		return _fail("scene_add_node: 未知节点类型 %s（V6）" % ntype)
	var n := obj as Node
	n.set_name(nname)
	par.add_child(n)
	n.owner = root  # 关键：PackedScene.pack 只打包 owner 链上的节点（E2E 发现：否则子节点不落盘）
	var err := _save_scene(root, ab)
	if err != OK:
		return _fail("scene_add_node: 保存失败 (err %d)" % err)
	return _ok("added %s(%s) under %s in %s" % [nname, ntype, parent_path if parent_path != "" else "root", _to_res(ab)])


func _scene_set_prop(a: Dictionary) -> Dictionary:
	var ab := _res_abs(str(a.get("scene", "")))
	var node_path := str(a.get("node_path", ""))
	var prop := str(a.get("property", ""))
	var ps := _load_scene(ab)
	if ps == null:
		return _fail("scene_set_prop: 场景加载失败 %s" % _to_res(ab))
	var root := ps.instantiate()
	var node := root.get_node(node_path) if node_path != "" else root
	if node == null:
		root.free()
		return _fail("scene_set_prop: 节点不存在 %s" % node_path)
	# 4.8 起 Object.set() 返回 void（不再返回 Error）；设置后用 get() 回读校验（V6）
	node.set(prop, _coerce_prop(node.get(prop), a.get("value")))
	if node.get(prop) == null and a.get("value") != null:
		root.free()
		return _fail("scene_set_prop: 属性 %s.%s 不存在（V6）" % [node_path, prop])
	var err := _save_scene(root, ab)
	if err != OK:
		return _fail("scene_set_prop: 保存失败 (err %d)" % err)
	return _ok("set %s.%s = %s in %s" % [node_path, prop, JSON.stringify(a.get("value")), _to_res(ab)])


func _coerce_prop(current: Variant, v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		if typeof(current) == TYPE_VECTOR2 and v.has("x") and v.has("y"):
			return Vector2(float(v["x"]), float(v["y"]))
		if typeof(current) == TYPE_VECTOR3 and v.has("x") and v.has("y") and v.has("z"):
			return Vector3(float(v["x"]), float(v["y"]), float(v["z"]))
		if typeof(current) == TYPE_COLOR and v.has("r") and v.has("g") and v.has("b"):
			return Color(float(v["r"]), float(v["g"]), float(v["b"]), float(v.get("a", 1.0)))
	if typeof(v) == TYPE_STRING and str(v).begins_with("res://"):
		# 属性是资源（Texture2D/AudioStream/Font/PackedScene...）时，字符串路径 → 加载资源
		if current == null or current is Resource:
			var r = load(str(v))
			if r != null:
				return r
	if typeof(v) == TYPE_ARRAY:
		if typeof(current) == TYPE_VECTOR2 and v.size() >= 2:
			return Vector2(float(v[0]), float(v[1]))
		if typeof(current) == TYPE_VECTOR3 and v.size() >= 3:
			return Vector3(float(v[0]), float(v[1]), float(v[2]))
		if typeof(current) == TYPE_COLOR and v.size() >= 3:
			return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	return v


func _scene_connect_signal(a: Dictionary) -> Dictionary:
	var ab := _res_abs(str(a.get("scene", "")))
	var from := str(a.get("from_node", ""))
	var sig := str(a.get("signal", ""))
	var to := str(a.get("to_node", ""))
	var method := str(a.get("method", ""))
	var ps := _load_scene(ab)
	if ps == null:
		return _fail("scene_connect_signal: 场景加载失败 %s" % _to_res(ab))
	var root := ps.instantiate()
	var src := root.get_node(from) if from != "" else root
	var dst := root.get_node(to) if to != "" else root
	if src == null or dst == null:
		root.free()
		return _fail("scene_connect_signal: 节点缺失 from=%s to=%s" % [from, to])
	var errc := src.connect(sig, Callable(dst, method), CONNECT_PERSIST)  # 必须带 PERSIST，否则 pack 不落盘（E2E 发现）
	if errc != OK:
		root.free()
		return _fail("scene_connect_signal: 连接失败 %s.%s -> %s.%s (err %d)" % [from, sig, to, method, errc])
	var err := _save_scene(root, ab)
	if err != OK:
		return _fail("scene_connect_signal: 保存失败 (err %d)" % err)
	return _ok("connected %s.%s -> %s.%s in %s" % [from, sig, to, method, _to_res(ab)])


func _run_project() -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("run_project: EditorInterface 不可用（非编辑器环境）")
	if ed.has_method("play_main_scene"):
		ed.play_main_scene()
		_game_running = true
		return _ok("main scene started (play_main_scene, V7)")
	# 4.8 起 play_editor 已删除（ADR-009）：只剩 play_main_scene 入口，
	# 其可用性仍由上面的 has_method 守卫保护（4.7 回退路径）。
	return _fail("run_project: 无可用运行入口（API 漂移，见 docs/PLAN.md V7）")


func _stop_project() -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("stop_project: EditorInterface 不可用")
	# 4.8 文档实证：停止方法名为 stop_playing_scene（旧名 stop_playing 已不存在）
	for m in ["stop_playing_scene", "stop_playing", "stop_current_scene_playing"]:
		if ed.has_method(m):
			ed.call(m)
			_game_running = false
			return _ok("game stopped via %s" % m)
	return _fail("stop_project: 无可用停止方法（V7，API 漂移）")


func _logs_tail(a: Dictionary) -> Dictionary:
	var n := int(a.get("lines", 50))
	var chunks: Array = []
	# 路 1：引擎标准输出（4.8 无 get_stdout → 动态 call 探测，V8）
	var eng: Object = Engine
	if eng.has_method("get_stdout"):
		var so := str(eng.call("get_stdout")).trim_suffix("\n")
		if so != "":
			chunks.append("[stdout]\n" + so)
	# 路 2：file_logging 日志（引擎源码实证：默认写 user://logs/godot.log；根目录兜底）
	var candidates: Array = []
	var da := DirAccess.open("user://")
	if da:
		for fname in da.get_files():
			if str(fname).get_extension().to_lower() == "log":
				candidates.append("user://" + str(fname))
	var dl := DirAccess.open("user://logs")
	if dl:
		for fname2 in dl.get_files():
			if str(fname2).get_extension().to_lower() == "log":
				candidates.append("user://logs/" + str(fname2))
	if candidates.is_empty():
		chunks.append("[hint] user:// 下未找到 *.log（确认 project.godot 的 debug/file_logging/enable_file_logging=true）")
	if da:
		candidates.sort()  # MVP：按文件名近似取最新；V8 后改按 mtime
		for c in candidates:
			var lf := FileAccess.open(c, FileAccess.READ)
			if lf:
				var lines := lf.get_as_text().split("\n", false)
				var tail := lines.slice(max(0, lines.size() - n), lines.size())
				lf.close()
				chunks.append("[%s]\n%s" % [c, "\n".join(tail)])
	if chunks.is_empty():
		return _fail("logs_tail: 无日志（游戏未运行过，或 file_logging 未生效，V8）")
	var all := "\n".join(chunks)
	var lines2 := all.split("\n", false)
	if str(a.get("level", "all")) == "error":
		var err_lines: Array = []
		for ln in lines2:
			var t := str(ln)
			if t.contains("ERROR") or t.contains("Parse Error") or t.contains("SCRIPT ERROR"):
				err_lines.append(t)
		if err_lines.is_empty():
			return _ok("(无 ERROR 行)")
		return _ok("\n".join(err_lines))
	return _ok("\n".join(lines2.slice(max(0, lines2.size() - n), lines2.size())))


func _screenshot(a: Dictionary) -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("screenshot: EditorInterface 不可用（非编辑器环境）")
	# 4.8 文档实证：截图入口是 EditorInterface.get_base_control()（根 Control），
	# 而非已删除的 get_root_control / 不暴露的 EditorMainLoop（V9）。
	var root_c: Control = null
	if ed.has_method("get_base_control"):
		root_c = ed.call("get_base_control")
	if root_c == null:
		return _fail("screenshot: get_base_control 不可用（V9）")
	var img: Image = root_c.get_viewport().get_texture().get_image()
	if img == null:
		return _fail("screenshot: 取图失败（V9）")
	var path := "user://gmws_screenshot.png"
	if img.save_png(path) != OK:
		return _fail("screenshot: 存 PNG 失败（V9）")
	var r := _ok("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	if bool(a.get("inline", false)):
		r["extra"] = [Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(path))]
	return r


func _asset_import(a: Dictionary) -> Dictionary:
	var src := str(a.get("source", ""))
	if src == "" or not src.begins_with("/"):
		return _fail("asset_import: source 需绝对路径（如 /sdcard/Download/ball.png）")
	if not FileAccess.file_exists(src):
		return _fail("asset_import: 源文件不存在 %s" % src)
	var dest := str(a.get("dest", ""))
	if dest == "":
		dest = "res://assets/" + src.get_file()
	if not dest.begins_with("res://"):
		dest = "res://" + dest
	var ab := _res_abs(dest)
	DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
	if not bool(a.get("overwrite", true)) and FileAccess.file_exists(ab):
		return _fail("asset_import: 目标已存在（overwrite=false）%s" % dest)
	var f := FileAccess.open(src, FileAccess.READ)
	if f == null:
		return _fail("asset_import: 打不开源文件 %s（存储权限？）" % src)
	var data: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var w := FileAccess.open(ab, FileAccess.WRITE)
	if w == null:
		return _fail("asset_import: 写目标失败 %s" % dest)
	w.store_buffer(data)
	w.close()
	# 触发编辑器导入扫描（新素材生成 .import 并进入资源系统）
	var ed := _editor()
	if ed != null and ed.has_method("get_resource_filesystem"):
		var fs = ed.call("get_resource_filesystem")
		if fs != null and fs.has_method("scan"):
			fs.call("scan")
	return _ok("imported %s -> %s (%d bytes)" % [src, dest, data.size()])


func _file_delete(a: Dictionary) -> Dictionary:
	var p := str(a.get("path", ""))
	if p == "" or not p.begins_with("res://"):
		return _fail("file_delete: 仅允许 res:// 路径（防误删工程外文件）")
	var ab := _res_abs(p)
	if not FileAccess.file_exists(ab):
		return _fail("file_delete: 文件不存在 %s" % p)
	var err := DirAccess.remove_absolute(ab)
	if err != OK:
		return _fail("file_delete: 删除失败 %s (err %d)" % [p, err])
	# 清理伴生文件（.uid / .import）
	for suffix in [".uid", ".import"]:
		var comp := ab + str(suffix)
		if FileAccess.file_exists(comp):
			DirAccess.remove_absolute(comp)
	var ed := _editor()
	if ed != null and ed.has_method("get_resource_filesystem"):
		var fs = ed.call("get_resource_filesystem")
		if fs != null and fs.has_method("scan"):
			fs.call("scan")
	return _ok("deleted %s" % p)


func _scene_remove_node(a: Dictionary) -> Dictionary:
	var ab := _res_abs(str(a.get("scene", "")))
	var node_path := str(a.get("node_path", ""))
	if node_path == "":
		return _fail("scene_remove_node: 需要 node_path（不允许删根节点）")
	var ps := _load_scene(ab)
	if ps == null:
		return _fail("scene_remove_node: 场景加载失败 %s" % _to_res(ab))
	var root := ps.instantiate()
	var node := root.get_node(node_path)
	if node == null:
		root.free()
		return _fail("scene_remove_node: 节点不存在 %s" % node_path)
	node.get_parent().remove_child(node)
	node.free()
	var err := _save_scene(root, ab)
	if err != OK:
		return _fail("scene_remove_node: 保存失败 (err %d)" % err)
	return _ok("removed %s from %s" % [node_path, _to_res(ab)])


func _scene_inspect(a: Dictionary) -> Dictionary:
	var ab := _res_abs(str(a.get("scene", "")))
	var ps := _load_scene(ab)
	if ps == null:
		return _fail("scene_inspect: 场景加载失败 %s" % str(a.get("scene", "")))
	var root := ps.instantiate()
	var lines: Array = []
	_dump_tree(root, root, lines, 0)
	root.free()
	return _ok("\n".join(lines))


func _dump_tree(node: Node, root: Node, out: Array, depth: int) -> void:
	var path := "." if node == root else str(root.get_path_to(node))
	var extra := ""
	if node is Node2D:
		extra = " pos=%s" % str((node as Node2D).position)
	elif node is Control:
		extra = " rect=%s" % str((node as Control).get_rect())
	elif node is Label:
		extra = " text=%s" % (node as Label).text
	out.append("%s%s [%s]%s" % ["  ".repeat(depth), node.name, node.get_class(), extra])
	for c in node.get_children():
		_dump_tree(c, root, out, depth + 1)


func _file_list(a: Dictionary) -> Dictionary:
	var dir := str(a.get("dir", "res://"))
	if not dir.ends_with("/"):
		dir += "/"
	var out: Array = []
	_scan_dir(dir, out, 0)
	if out.is_empty():
		return _ok("(空)")
	return _ok("\n".join(out))


func _scan_dir(dir: String, out: Array, depth: int) -> void:
	if depth > 6:
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		var fn := str(f)
		if fn.ends_with(".import"):
			continue
		out.append(dir + fn)
	for sub in d.get_directories():
		var sn := str(sub)
		if sn == ".godot" or sn.begins_with("."):
			continue
		_scan_dir(dir + sn + "/", out, depth + 1)


func _template_files(template: String, title: String) -> Array:
	var icon := ("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"128\" height=\"128\">"
		+ "<rect width=\"128\" height=\"128\" fill=\"#478cbf\"/><circle cx=\"64\" cy=\"64\" r=\"40\" fill=\"#fff\"/></svg>")
	var project_godot := ("; GMWS 脚手架（Godot 4.8，ADR-001）\n"
		+ "config/name=\"%s\"\n"
		+ "config/description=\"GMWS project: %s\"\n\n"
		+ "[application]\nrun/main_scene=\"res://main.tscn\"\nconfig/icon=\"res://icon.svg\"\n\n"
		+ "[debug]\nfile_logging/enable_file_logging=true\n") % [title, title]
	if template == "platformer":
		var scene := ("[gd_scene load_steps=3 format=3]\n\n"
			+ "[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1_main\"]\n\n"
			+ "[node name=\"Main\" type=\"Node2D\"]\nscript = ExtResource(\"1_main\")\n\n"
			+ "[node name=\"Player\" type=\"CharacterBody2D\" parent=\".\"]\nposition = Vector2(100, 300)\n\n"
			+ "[node name=\"Camera2D\" type=\"Camera2D\" parent=\"Player\"]\n")
		var gd := ("extends Node2D\n\n## GMWS 平台骨架：左右移动+跳跃（触控/键盘都行，按需改）\n"
			+ "var _vy := 0.0\nvar _speed := 220.0\nvar _player: CharacterBody2D\n\n"
			+ "func _ready() -> void:\n\t_player = $Player\n\tprint(\"[gmws] platformer ready\")\n\n"
			+ "func _physics_process(delta: float) -> void:\n"
			+ "\tvar dir := Input.get_axis(\"ui_left\", \"ui_right\")\n"
			+ "\t_player.velocity.x = dir * _speed\n"
			+ "\t_vy += 900.0 * delta\n"
			+ "\tif _player.is_on_floor():\n"
			+ "\t\t_vy = 0.0\n"
			+ "\t\tif Input.is_action_just_pressed(\"ui_accept\"):\n"
			+ "\t\t\t_vy = -420.0\n"
			+ "\t_player.velocity.y = _vy\n"
			+ "\t_player.move_and_slide()\n")
		return [["project.godot", project_godot], [".gitignore", ".godot/\n*.import\n"], ["icon.svg", icon], ["main.tscn", scene], ["main.gd", gd]]
	if template == "ui":
		var scene2 := ("[gd_scene load_steps=2 format=3]\n\n"
			+ "[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1_main\"]\n\n"
			+ "[node name=\"Main\" type=\"Control\"]\nscript = ExtResource(\"1_main\")\n\n"
			+ "[node name=\"Title\" type=\"Label\" parent=\".\"]\noffset_left = 24.0\noffset_top = 24.0\ntext = \"GMWS UI\"\n\n"
			+ "[node name=\"StartButton\" type=\"Button\" parent=\".\"]\noffset_left = 24.0\noffset_top = 80.0\ntext = \"开始\"\n")
		var gd2 := ("extends Control\n\n## GMWS UI 骨架：按钮连信号\n"
			+ "func _ready() -> void:\n\tprint(\"[gmws] ui ready\")\n\n"
			+ "func _on_start_button_pressed() -> void:\n\tprint(\"[gmws] start pressed\")\n")
		return [["project.godot", project_godot], [".gitignore", ".godot/\n*.import\n"], ["icon.svg", icon], ["main.tscn", scene2], ["main.gd", gd2]]
	# basic
	var main_scene := ("[gd_scene load_steps=2 format=3]\n\n"
		+ "[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1_main\"]\n\n"
		+ "[node name=\"Main\" type=\"Node\"]\nscript = ExtResource(\"1_main\")\n")
	var main_gd := ("extends Node\n\n## GMWS 脚手架主脚本：运行后向日志写一行（logs_tail 可读）。\n"
		+ "func _ready() -> void:\n\tprint(\"[gmws] hello from \", name)\n")
	return [["project.godot", project_godot], [".gitignore", ".godot/\n*.import\n"], ["icon.svg", icon], ["main.tscn", main_scene], ["main.gd", main_gd]]


func _resource_create(a: Dictionary) -> Dictionary:
	var path := str(a.get("path", ""))
	var type := str(a.get("type", ""))
	if path == "" or type == "":
		return _fail("resource_create: 需要 path 与 type")
	if not path.begins_with("res://"):
		path = "res://" + path
	var ab := _res_abs(path)
	DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
	var obj: Object = ClassDB.instantiate(type)
	if obj == null or not (obj is Resource):
		return _fail("resource_create: 未知资源类型 %s" % type)
	var res := obj as Resource
	var props: Variant = a.get("properties", {})
	if typeof(props) == TYPE_DICTIONARY:
		for k in props:
			res.set(str(k), _coerce_prop(res.get(str(k)), props[k]))
	var err := ResourceSaver.save(res, ab)
	if err != OK:
		return _fail("resource_create: 保存失败 (err %d)" % err)
	return _ok("created %s (%s)" % [path, type])


func _resource_set(a: Dictionary) -> Dictionary:
	var path := str(a.get("path", ""))
	var prop := str(a.get("property", ""))
	if path == "" or prop == "":
		return _fail("resource_set: 需要 path 与 property")
	if not path.begins_with("res://"):
		path = "res://" + path
	var ab := _res_abs(path)
	if not FileAccess.file_exists(ab):
		return _fail("resource_set: 资源不存在 %s" % path)
	var res: Resource = ResourceLoader.load(ab, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null:
		return _fail("resource_set: 加载失败 %s" % path)
	res.set(prop, _coerce_prop(res.get(prop), a.get("value")))
	var err := ResourceSaver.save(res, ab)
	if err != OK:
		return _fail("resource_set: 保存失败 (err %d)" % err)
	return _ok("set %s.%s = %s" % [path, prop, JSON.stringify(a.get("value"))])
