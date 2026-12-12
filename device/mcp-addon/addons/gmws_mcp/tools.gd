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

func call(name: String, args: Variant) -> Dictionary:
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
		_:
			return _fail("unknown tool: %s" % name)


# ---------- 公共小工具 ----------

func _fail(s: String) -> Dictionary:
	return {"ok": false, "error": s}


func _ok(s: String) -> Dictionary:
	return {"ok": true, "text": s}


func _editor() -> EditorInterface:
	return EditorInterface.get_editor_interface()


func _project_root_abs() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/")


func _res_abs(p: String) -> String:
	if p.begins_with("res://"):
		return ProjectSettings.globalize_path(p)
	return _project_root_abs().path_join(p)


func _to_res(ab: String) -> String:
	var root := _project_root_abs()
	if ab.begins_with(root):
		return "res://" + ab.trim_prefix(root).trim_prefix("/")
	return ab


func _valid_dir_name(s: String) -> bool:
	if s == "":
		return false
	for c in s:
		if not (c.is_ascii_lowercase_alpha() or c.is_ascii_uppercase_alpha()
				or c.is_ascii_digit() or c == "_" or c == "-"):
			return false
	return true


func _base_no_ext(s: String) -> String:
	var i := s.rfind(".")
	return s.substr(0, i) if i > 0 else s


# ---------- 工具实现 ----------

func _editor_status() -> Dictionary:
	var v: Variant = Engine.get_version_info()
	var vs := String((v as Version).string if "string" in v else v)
	var r := _ok("godot=%s project=%s mcp=tcp://127.0.0.1:%d uptime=%.1fs running=%s" % [
		vs,
		ProjectSettings.get_project_name(),
		_mcp_port,
		(Time.get_ticks_msec() - _start_ms) / 1000.0,
		str(_game_running)])
	r["detail"] = {
		"godot_version": vs,
		"project_name": ProjectSettings.get_project_name(),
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
	var icon := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"128\" height=\"128\">"
		+ "<rect width=\"128\" height=\"128\" fill=\"#478cbf\"/><circle cx=\"64\" cy=\"64\" r=\"40\" fill=\"#fff\"/></svg>"
	var main_scene := "[gd_scene load_steps=2 format=3]\n\n"
		+ "[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1_main\"]\n\n"
		+ "[node name=\"Main\" type=\"Node\"]\nscript = ExtResource(\"1_main\")\n"
	var main_gd := "extends Node\n\n## GMWS 脚手架主脚本：运行后向日志写一行（logs_tail 可读）。\n"
		+ "func _ready() -> void:\n\tprint(\"[gmws] hello from \", name)\n"
	var project_godot := "; GMWS 脚手架（Godot 4.8，ADR-001）\n"
		+ "config/name=\"%s\"\n"
		+ "config/description=\"GMWS project: %s\"\n\n"
		+ "[application]\nrun/main_scene=\"res://main.tscn\"\nconfig/icon=\"res://icon.svg\"\n\n"
		+ "[debug]\nfile_logging/enable_log_file=true\n" % [title, title]
	var files := [
		["project.godot", project_godot],
		[".gitignore", ".godot/\n*.import\n"],
		["icon.svg", icon],
		["main.tscn", main_scene],
		["main.gd", main_gd],
	]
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
	var rc := OS.execute(exe, PackedStringArray(["--editor", "--path", pdir]), "", true)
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
	var buf := f.get_as_buffer()
	f.close()
	var txt := buf.get_string_from_utf8()
	if txt.contains("\uFFFD"):
		var r := _ok("%s: binary (%d bytes) -> base64" % [ab, buf.size()])
		r["detail"] = {"base64": buf.get_base64()}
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
	var ps: PackedScene = load(ab)
	if ps == null:
		push_warning("[gmws-mcp] load(%s) 失败" % ab)
	return ps


func _save_scene(root: Node, ab: String) -> int:
	var out := PackedScene.new()
	out.pack(root)
	var err := ResourceSaver.save(out, ab)  # .tscn → 文本格式（V5）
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
	var err2: int = node.set(prop, a.get("value"))
	if err2 != OK:
		root.free()
		return _fail("scene_set_prop: 属性设置失败 %s.%s (err %d, V6)" % [node_path, prop, err2])
	var err := _save_scene(root, ab)
	if err != OK:
		return _fail("scene_set_prop: 保存失败 (err %d)" % err)
	return _ok("set %s.%s = %s in %s" % [node_path, prop, JSON.stringify(a.get("value")), _to_res(ab)])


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
	var errc := src.connect(sig, Callable(dst, method))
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
	if ed.has_method("play_editor"):
		ed.play_editor()
		_game_running = true
		return _ok("game started in editor (play_editor, V7)")
	return _fail("run_project: 无可用运行入口（API 漂移，见 docs/PLAN.md V7）")


func _stop_project() -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("stop_project: EditorInterface 不可用")
	if ed.has_method("stop_playing"):
		ed.stop_playing()
		_game_running = false
		return _ok("game stopped")
	return _fail("stop_project: stop_playing 不可用（V7）")


func _logs_tail(a: Dictionary) -> Dictionary:
	var n := int(a.get("lines", 50))
	var chunks: Array = []
	# 路 1：引擎标准输出（API 存在才用，V8 探测）
	if Engine.has_method("get_stdout"):
		var so := str(Engine.get_stdout()).trim_suffix("\n")
		if so != "":
			chunks.append("[stdout]\n" + so)
	# 路 2：user:// 下 file_logging 日志（MVP 扫 *.log，实际文件名待 V8 确认）
	var da := DirAccess.open("user://")
	if da:
		var candidates: Array = []
		for fname in da.get_files():
			if str(fname).get_extension().to_lower() == "log":
				candidates.append("user://" + str(fname))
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
	return _ok("\n".join(lines2.slice(max(0, lines2.size() - n), lines2.size())))


func _screenshot(a: Dictionary) -> Dictionary:
	var ed := _editor()
	if ed == null:
		return _fail("screenshot: EditorInterface 不可用")
	if not ed.has_method("get_root_control"):
		return _fail("screenshot: get_root_control 不可用（V9）")
	var root_c: Control = ed.get_root_control()
	if root_c == null:
		return _fail("screenshot: 根控件为空（V9）")
	var img: Image = root_c.get_viewport().get_texture().get_image()
	var path := "user://gmws_screenshot.png"
	var err := img.save_png(path)
	if err != OK or img == null:
		return _fail("screenshot: 取图失败 (err %d, V9)" % err)
	var r := _ok("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	if bool(a.get("inline", false)):
		var bytes := FileAccess.get_file_as_bytes(path)
		r["extra"] = [bytes.get_base64()]
	return r
