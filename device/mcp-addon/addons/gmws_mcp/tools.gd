@tool
class_name GmwsTools
extends RefCounted
## GMWS 13 个工具的 GDScript 实现（Godot 4.8 移动编辑器内运行）。
## 结果约定：{"ok":true,"text":String, "extra":Array?(base64 等)} 或 {"ok":false,"error":String}。
## 所有外部编辑器 API 带版本守卫（ADR-009）；实机不确定点见 docs/PLAN.md V3–V10。

const SCHEMA_PATH := "res://addons/gmws_mcp/gmws_tools.json"

const RUNTIME_PORT := 8766
const RUNTIME_TOOLS := ["runtime_status", "runtime_screenshot", "runtime_perf", "runtime_tree",
	"runtime_get", "runtime_set", "runtime_call", "runtime_eval", "input_tap", "input_swipe", "input_key"]

var _mcp_port := 8765
var _start_ms := 0
var _game_running := false
var _run := {"id": "", "started_at": 0.0, "main_scene": ""}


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
	if RUNTIME_TOOLS.has(name):
		return _rt_request(name, a)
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
		"run_status":
			return _run_status()
		"editor_reload":
			return _editor_reload(a)
		"file_write_batch":
			return _file_write_batch(a)
		"project_sync":
			return _project_sync(a)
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
	# 1) 运行前磁盘刷新（外部同步后编辑器可能还拿着旧场景/旧脚本，反馈 B7）
	var fresh := _reload_from_disk(false)
	# 2) 主场景校验
	var main_scene := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if main_scene == "":
		return _fail("run_project: 工程未设置主场景（项目设置 → 应用 → 运行 → 主场景；或 project_new 脚手架自带）")
	if not FileAccess.file_exists(_res_abs(main_scene)):
		return _fail("run_project: 主场景文件不存在 %s（外部写入后请先 editor_reload）" % main_scene)
	# 3) 启动
	if ed.has_method("play_main_scene"):
		ed.play_main_scene()
	elif ed.has_method("play_current_scene"):
		ed.play_current_scene()
	else:
		return _fail("run_project: 无可用运行入口（API 漂移，见 docs/PLAN.md V7）")
	_game_running = true
	var run_id := "r%d" % int(Time.get_unix_time_from_system())
	_run = {"id": run_id, "started_at": Time.get_unix_time_from_system(), "main_scene": main_scene}
	var note := str(fresh.get("text", "")) if fresh.get("ok", false) else str(fresh.get("error", ""))
	return _ok("run %s started · main_scene=%s · %s" % [run_id, main_scene, note])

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
	var sel := str(a.get("run_id", "last"))
	var errors_only := bool(a.get("errors_only", false)) or str(a.get("level", "all")) == "error"
	var max_bytes := int(a.get("max_bytes", 65536))
	var since_s := float(a.get("since_s", 0.0))
	var now := Time.get_unix_time_from_system()
	var picked := _pick_run_log(sel)
	if picked.is_empty():
		return _fail("logs_tail: 还没找到日志（先 run_project 跑一次）")
	var files: Array = []
	if sel == "all":
		files = _log_files()
	else:
		files = [picked]
	if since_s > 0.0:
		var cut := now - since_s
		var kept: Array = []
		for l in files:
			if float(l["mtime"]) >= cut:
				kept.append(l)
		files = kept
		if files.is_empty():
			return _ok("(最近 %ds 内没有日志文件)" % int(since_s))
	var header: Array = []
	var body: Array = []
	for l in files:
		header.append("# %s mtime=%d" % [str(l["name"]), int(float(l["mtime"]))])
		var f := FileAccess.open(str(l["path"]), FileAccess.READ)
		if f == null:
			continue
		var txt := f.get_as_text()
		f.close()
		for ln in txt.split("\n", false):
			body.append(str(ln))
	if errors_only:
		var errs: Array = []
		for ln in body:
			var t := str(ln)
			if t.contains("ERROR") or t.contains("SCRIPT ERROR") or t.contains("Parse Error"):
				errs.append(t)
		if errs.is_empty():
			return _ok("(无 ERROR 行) " + " ".join(header))
		body = errs
	var tail := body.slice(max(0, body.size() - n), body.size())
	var out := " ".join(header) + "\n" + "\n".join(tail)
	if max_bytes > 0 and out.to_utf8_buffer().size() > max_bytes:
		var b := out.to_utf8_buffer()
		out = "...(截断) " + b.slice(b.size() - max_bytes, b.size()).get_string_from_utf8()
	return _ok(out)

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
	if src == "":
		return _fail("asset_import: 缺 source")
	if src.begins_with("res://"):
		src = _res_abs(src)
	if not src.begins_with("/"):
		return _fail("asset_import: source 需 /sdcard 绝对路径或 res:// 路径")
	if DirAccess.dir_exists_absolute(src):
		return _import_dir(src, str(a.get("dest", "")), bool(a.get("overwrite", true)))
	if not FileAccess.file_exists(src):
		return _fail("asset_import: 源不存在 %s" % src)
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
	_fs_scan()
	return _ok("imported %s -> %s (%d bytes)" % [src, dest, data.size()])


func _import_dir(src_dir: String, dest: String, overwrite: bool) -> Dictionary:
	var base := src_dir.trim_suffix("/")
	var dirname := base.get_file()
	var dest_root := dest
	if dest_root == "":
		dest_root = "res://assets/" + dirname
	if not dest_root.begins_with("res://"):
		dest_root = "res://" + dest_root
	if not dest_root.ends_with("/"):
		dest_root += "/"
	var state := {"w": 0, "s": 0, "e": 0}
	_import_dir_walk(base, base, dest_root, overwrite, state)
	_fs_scan()
	return _ok("imported dir %s -> %s (%d files, skipped %d, failed %d)" % [src_dir, dest_root, state["w"], state["s"], state["e"]])


func _import_dir_walk(root_dir: String, cur: String, dest_root: String, overwrite: bool, state: Dictionary) -> void:
	var da := DirAccess.open(cur)
	if da == null:
		state["e"] += 1
		return
	for fn in da.get_files():
		var n := str(fn)
		if n.ends_with(".import") or n.ends_with(".uid"):
			state["s"] += 1
			continue
		var rel := cur.trim_prefix(root_dir).trim_prefix("/")
		var target := dest_root + (rel + "/" if rel != "" else "") + n
		var ab := _res_abs(target)
		DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
		if not overwrite and FileAccess.file_exists(ab):
			state["s"] += 1
			continue
		var f := FileAccess.open(cur.path_join(n), FileAccess.READ)
		if f == null:
			state["e"] += 1
			continue
		var data: PackedByteArray = f.get_buffer(f.get_length())
		f.close()
		var w := FileAccess.open(ab, FileAccess.WRITE)
		if w == null:
			state["e"] += 1
			continue
		w.store_buffer(data)
		w.close()
		state["w"] += 1
	for sub in da.get_directories():
		var sn := str(sub)
		if sn == ".godot" or sn.begins_with("."):
			continue
		_import_dir_walk(root_dir, cur.path_join(sn), dest_root, overwrite, state)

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
	var glob := str(a.get("glob", ""))
	var with_meta := bool(a.get("with_meta", false))
	var out: Array = []
	_scan_dir(dir, out, 0)
	if glob != "":
		var kept: Array = []
		for p in out:
			var sp := str(p)
			if sp.match(glob) or sp.trim_prefix("res://").match(glob) or sp.get_file().match(glob):
				kept.append(p)
		out = kept
	if out.is_empty():
		return _ok("(空)")
	if not with_meta:
		return _ok("\n".join(out))
	var lines: Array = []
	for p in out:
		var ab := _res_abs(str(p))
		var f := FileAccess.open(ab, FileAccess.READ)
		var size := 0
		if f != null:
			size = f.get_length()
			f.close()
		var mt := int(FileAccess.get_modified_time(ab))
		lines.append("%s  %d B  mtime=%d" % [str(p), size, mt])
	return _ok("\n".join(lines))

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


# ---------- 运行状态 / 重载 / 批量 / 同步 ----------

func _fs_scan() -> void:
	var ed := _editor()
	if ed == null:
		return
	if ed.has_method("get_resource_filesystem"):
		var efs = ed.call("get_resource_filesystem")
		if efs != null and efs.has_method("scan"):
			efs.call("scan")


func _log_files() -> Array:
	var out: Array = []
	for dir in ["user://logs", "user://"]:
		var da := DirAccess.open(dir)
		if da == null:
			continue
		for f in da.get_files():
			var fn := str(f)
			if fn.get_extension().to_lower() != "log":
				continue
			var p: String = (str(dir) + "/" + fn) if str(dir) != "user://" else ("user://" + fn)
			var mt := int(FileAccess.get_modified_time(p))
			out.append({"path": p, "name": fn, "mtime": float(mt)})
	out.sort_custom(func(x, y): return float(x["mtime"]) > float(y["mtime"]))
	return out


func _file_has_text(path: String, needle: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var t := f.get_as_text()
	f.close()
	return t.contains(needle)


func _pick_run_log(sel: String) -> Dictionary:
	var logs := _log_files()
	if logs.is_empty():
		return {}
	if sel != "" and sel != "last":
		for l in logs:
			if str(l["name"]) == sel or str(l["path"]) == sel:
				return l
		return {}
	var started := float(_run.get("started_at", 0.0))
	var cands: Array = []
	for l in logs:
		if started <= 0.0 or float(l["mtime"]) >= started - 2.0:
			cands.append(l)
	if cands.is_empty():
		cands = logs
	for l in cands:
		if _file_has_text(str(l["path"]), "OpenGL API"):
			return l
	return cands[0]


func _run_error_count() -> int:
	var picked := _pick_run_log("last")
	if picked.is_empty():
		return -1
	var f := FileAccess.open(str(picked["path"]), FileAccess.READ)
	if f == null:
		return -1
	var txt := f.get_as_text()
	f.close()
	var n := 0
	for ln in txt.split("\n", false):
		var t := str(ln)
		if t.contains("ERROR") or t.contains("SCRIPT ERROR") or t.contains("Parse Error"):
			n += 1
	return n


func _run_status() -> Dictionary:
	var ed := _editor()
	var playing := false
	var playing_scene := ""
	if ed != null:
		if ed.has_method("is_playing_scene"):
			playing = bool(ed.call("is_playing_scene"))
		if ed.has_method("get_playing_scene"):
			playing_scene = str(ed.call("get_playing_scene"))
	var lines: Array = []
	lines.append("playing=%s playing_scene=%s run_id=%s main_scene=%s" % [
		str(playing), playing_scene if playing_scene != "" else "-",
		str(_run.get("id", "")) if str(_run.get("id", "")) != "" else "-",
		str(_run.get("main_scene", "")) if str(_run.get("main_scene", "")) != "" else "-"])
	var rt := _rt_request("runtime_status", {}, 1200)
	if rt.get("ok", false):
		lines.append("runtime=" + str(rt.get("text", "")))
	else:
		lines.append("runtime=未连接（" + str(rt.get("error", "")) + "）")
	var errs := _run_error_count()
	lines.append("errors=%s" % (str(errs) if errs >= 0 else "?"))
	if playing and not rt.get("ok", false):
		lines.append("hint: 游戏在跑但 runtime 桥未连上——确认工程注入了 GMWSRuntime autoload（bin/gmws-install.sh）并重启编辑器；或游戏刚起，等 1s 再试")
	return _ok("\n".join(lines))


func _reload_from_disk(verbose: bool = true) -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("editor_reload: EditorInterface 不可用（非编辑器环境）")
	var notes: Array = []
	# 1) 外部修改自动重载脚本（默认已开，显式保证）
	var es = null
	if ed.has_method("get_editor_settings"):
		es = ed.call("get_editor_settings")
	if es != null and es.has_method("has_setting") and es.has_method("set_setting"):
		for key in ["text_editor/behavior/files/auto_reload_scripts_on_external_change"]:
			if bool(es.call("has_setting", key)):
				es.call("set_setting", key, true)
				notes.append("auto_reload")
				break
	# 2) 扫描
	var efs = null
	if ed.has_method("get_resource_filesystem"):
		efs = ed.call("get_resource_filesystem")
	if efs != null and efs.has_method("scan"):
		efs.call("scan")
		notes.append("scan")
	# 3) 重载打开的场景
	if ed.has_method("get_open_scenes") and ed.has_method("reload_scene_from_path"):
		var opens = ed.call("get_open_scenes")
		if typeof(opens) == TYPE_ARRAY:
			for s2 in opens:
				var sp := str(s2)
				if sp != "" and FileAccess.file_exists(ProjectSettings.globalize_path(sp)):
					ed.call("reload_scene_from_path", sp)
					notes.append("scene:" + sp.get_file())
	# 4) 重载脚本
	if ed.has_method("get_script_editor"):
		var se = ed.call("get_script_editor")
		if se != null and se.has_method("reload_open_files"):
			se.call("reload_open_files")
			notes.append("scripts")
	# 5) 再扫一次（类缓存第二次才认新 class_name，实机反馈）
	if efs != null and efs.has_method("scan"):
		efs.call("scan")
		notes.append("rescan")
	return _ok("reloaded: " + (", ".join(notes) if not notes.is_empty() else "nothing"))


func _editor_reload(a: Dictionary) -> Dictionary:
	return _reload_from_disk(true)


func _file_write_batch(a: Dictionary) -> Dictionary:
	var files = a.get("files", {})
	if typeof(files) != TYPE_DICTIONARY or (files as Dictionary).is_empty():
		return _fail("file_write_batch: files 需为 {路径: 内容}")
	var ok_n := 0
	var failed: Array = []
	for k in files:
		var p := str(k)
		if not p.begins_with("res://"):
			p = "res://" + p
		var ab := _res_abs(p)
		DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
		var f := FileAccess.open(ab, FileAccess.WRITE)
		if f == null:
			failed.append(p)
			continue
		f.store_string(str(files[k]))
		f.close()
		ok_n += 1
	_fs_scan()
	return _ok("wrote %d files%s" % [ok_n, (", failed: " + ", ".join(failed)) if not failed.is_empty() else ""])


func _project_sync(a: Dictionary) -> Dictionary:
	var zpath := str(a.get("zip", ""))
	if zpath == "" or not zpath.begins_with("/"):
		return _fail("project_sync: zip 需 /sdcard 绝对路径")
	if not FileAccess.file_exists(zpath):
		return _fail("project_sync: zip 不存在 %s" % zpath)
	if not ClassDB.class_exists("ZIPReader"):
		return _fail("project_sync: 当前引擎无 ZIPReader")
	var z = ClassDB.instantiate("ZIPReader")
	if z.open(zpath) != OK:
		return _fail("project_sync: 打不开 zip %s" % zpath)
	var preserve_addons := bool(a.get("preserve_addons", true))
	var excludes: Array = a.get("exclude", [".godot/"])
	if typeof(excludes) != TYPE_ARRAY:
		excludes = [".godot/"]
	var names: PackedStringArray = z.get_files()
	var written := 0
	var skipped := 0
	var failed := 0
	for name in names:
		var n := str(name)
		if n.ends_with("/") or n.begins_with("/") or n.contains(".."):
			skipped += 1
			continue
		if n.begins_with(".godot/") or n.begins_with(".git/"):
			skipped += 1
			continue
		if preserve_addons and n.begins_with("addons/"):
			skipped += 1
			continue
		var ex_hit := false
		for ex in excludes:
			if n.begins_with(str(ex)):
				ex_hit = true
				break
		if ex_hit:
			skipped += 1
			continue
		var data: PackedByteArray = z.read_file(n)
		var ab := _res_abs("res://" + n)
		DirAccess.make_dir_recursive_absolute(ab.get_base_dir())
		var w := FileAccess.open(ab, FileAccess.WRITE)
		if w == null:
			failed += 1
			continue
		w.store_buffer(data)
		w.close()
		written += 1
	z.close()
	if written > 0:
		_reload_from_disk(false)
	return _ok("synced %d files (skipped %d, failed %d)%s" % [written, skipped, failed,
		" · auto reloaded" if written > 0 else ""])


# ---------- 运行时桥代理（编辑器 → 游戏内 127.0.0.1:8766） ----------

func _frame(obj: Dictionary) -> PackedByteArray:
	var payload := JSON.stringify(obj).to_utf8_buffer()
	var out := PackedByteArray([
		(int(payload.size()) >> 24) & 0xFF, (int(payload.size()) >> 16) & 0xFF,
		(int(payload.size()) >> 8) & 0xFF, payload.size() & 0xFF])
	out.append_array(payload)
	return out


func _content_text(res: Dictionary) -> String:
	var parts: Array = []
	for c in res.get("content", []):
		if typeof(c) == TYPE_DICTIONARY:
			parts.append(str(c.get("text", "")))
	return "\n".join(parts)


func _rt_request(name: String, args: Dictionary, timeout_ms: int = 8000) -> Dictionary:
	if not ClassDB.class_exists("StreamPeerTCP"):
		return _fail("runtime: StreamPeerTCP 不可用")
	var peer = ClassDB.instantiate("StreamPeerTCP")
	if int(peer.connect_to_host("127.0.0.1", RUNTIME_PORT)) != OK:
		return _fail("runtime 未连接（127.0.0.1:%d）：游戏未运行，或工程未注入 GMWSRuntime autoload（运行 bin/gmws-install.sh 后重启编辑器）" % RUNTIME_PORT)
	var dl := Time.get_ticks_msec() + 900
	while int(peer.get_status()) != 2 and Time.get_ticks_msec() < dl:
		peer.poll()
		OS.delay_msec(3)
	if int(peer.get_status()) != 2:
		peer.disconnect_from_host()
		return _fail("runtime 未连接（127.0.0.1:%d）：游戏未运行，或 GMWSRuntime autoload 未生效" % RUNTIME_PORT)
	var payload := _frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
	payload.append_array(_frame({"jsonrpc": "2.0", "id": 2, "method": "tools/call",
		"params": {"name": name, "arguments": args}}))
	peer.put_data(payload)
	var rx := PackedByteArray()
	var dl2 := Time.get_ticks_msec() + maxi(500, timeout_ms)
	while Time.get_ticks_msec() < dl2:
		peer.poll()
		var avail := int(peer.get_available_bytes())
		if avail > 0:
			var g: Array = peer.get_data(avail)
			if int(g[0]) == 0:
				rx.append_array(g[1])
			while rx.size() >= 4:
				var need := 4 + int(rx[0]) * 16777216 + int(rx[1]) * 65536 + int(rx[2]) * 256 + int(rx[3])
				if rx.size() < need:
					break
				var body := rx.slice(4, need)
				rx = rx.slice(need)
				var msg: Variant = JSON.parse_string(body.get_string_from_utf8())
				if typeof(msg) != TYPE_DICTIONARY:
					continue
				if int(msg.get("id", 0)) == 2:
					peer.disconnect_from_host()
					var res = msg.get("result", {})
					if typeof(res) != TYPE_DICTIONARY:
						return _fail("runtime: 响应异常 " + str(msg.get("error", "")))
					if res.get("isError", false):
						return _fail("runtime: " + _content_text(res))
					var r := {"ok": true, "text": _content_text(res)}
					var extras: Array = []
					var items: Array = res.get("content", [])
					for i in range(1, items.size()):
						extras.append(str(items[i].get("text", "")))
					if not extras.is_empty():
						r["extra"] = extras
					return r
		OS.delay_msec(2)
	peer.disconnect_from_host()
	return _fail("runtime: 等待响应超时（%dms）——游戏可能卡住/已退出，或切后台被 Android 暂停" % timeout_ms)