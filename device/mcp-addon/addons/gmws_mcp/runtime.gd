extends Node
## GMWSRuntime —— 注入到运行中游戏内的调试桥 autoload（GMWS v0.2）。
##
## 在游戏进程内起一个本地 TCP JSON-RPC 服务（默认 127.0.0.1:8766），
## 提供：游戏截图 / 输入注入 / 运行时节点树 / 属性读写 / 方法调用 / 表达式求值 / 性能采样。
## 协议与编辑器侧一致：4B 大端长度前缀 + UTF-8 JSON（JSON-RPC 2.0 的 MCP tools 子集）。
## 仅监听本机回环；不想用时在 project.godot 设 [gmws] runtime/enabled=false 或环境变量 GMWS_RUNTIME=0。
## 由 bin/gmws-install.sh 写入 [autoload] GMWSRuntime="*res://addons/gmws_mcp/runtime.gd"。

const SERVER_NAME := "gmws-runtime"
const SERVER_VERSION := "0.2.0"
const DEFAULT_PORT := 8766
const MAX_CLIENTS := 8
const RUNTIME_TOOLS := ["runtime_status", "runtime_screenshot", "runtime_perf", "runtime_tree",
	"runtime_get", "runtime_set", "runtime_call", "runtime_eval", "input_tap", "input_swipe", "input_key"]
const MAX_QUEUE := 32

var _server = null            # TCPServer
var _clients: Array = []      # [{peer: StreamPeerTCP, rx: PackedByteArray}]
var _started := false
var _started_at := 0.0
var _port := DEFAULT_PORT
var _queue: Array = []        # 串行执行队列（保证多个客户端请求不交叉 await）
var _busy := false
# 性能滚动采样
var _perf_t: Array = []
var _perf_fps: Array = []
var _perf_process: Array = []
var _perf_physics: Array = []


func _ready() -> void:
	if _disabled():
		set_process(false)
		return
	var env_port := OS.get_environment("GMWS_RUNTIME_PORT")
	var cfg_port := int(ProjectSettings.get_setting("gmws/runtime/port", 0))
	_port = int(env_port) if env_port != "" else (cfg_port if cfg_port > 0 else DEFAULT_PORT)
	_started_at = Time.get_unix_time_from_system()
	if not ClassDB.class_exists("TCPServer"):
		push_warning("[gmws-runtime] 需要 Godot 4.8+（TCPServer 不存在）")
		set_process(false)
		return
	_server = ClassDB.instantiate("TCPServer")
	var err = _server.listen(_port)
	if int(err) != 0:
		push_warning("[gmws-runtime] listen(%d) 失败: %s" % [_port, str(err)])
		_server = null
		set_process(false)
		return
	_started = true
	print("[gmws-runtime] listening on 127.0.0.1:%d (pid %d)" % [_port, OS.get_process_id()])


func _disabled() -> bool:
	if OS.get_environment("GMWS_RUNTIME") == "0":
		return true
	if ProjectSettings.has_setting("gmws/runtime/enabled"):
		return not bool(ProjectSettings.get_setting("gmws/runtime/enabled"))
	return false


func _exit_tree() -> void:
	_started = false
	for c in _clients:
		_close_peer(c["peer"])
	_clients.clear()
	if _server != null:
		_server.stop()


func _close_peer(peer) -> void:
	if peer != null:
		if peer.has_method("disconnect_from_host"):
			peer.disconnect_from_host()
		elif peer.has_method("close"):
			peer.close()


func _process(delta: float) -> void:
	_sample_perf(delta)
	if not _started or _server == null:
		return
	while _server.is_connection_available():
		if _clients.size() >= MAX_CLIENTS:
			break
		var peer = _server.take_connection()
		_clients.append({"peer": peer, "rx": PackedByteArray()})
	# 读所有客户端
	var i := _clients.size() - 1
	while i >= 0:
		var c: Dictionary = _clients[i]
		var peer = c["peer"]
		if int(peer.get_status()) != 2:
			_clients.remove_at(i)
			i -= 1
			continue
		var avail := int(peer.get_available_bytes())
		if avail > 0:
			var g: Array = peer.get_data(avail)
			if int(g[0]) == 0:
				var rx: PackedByteArray = c["rx"]
				rx.append_array(g[1])
				c["rx"] = rx
				_drain_frames(c)
		i -= 1
	_pump_queue()


func _drain_frames(c: Dictionary) -> void:
	var rx: PackedByteArray = c["rx"]
	while rx.size() >= 4:
		var need := 4 + int(rx[0]) * 16777216 + int(rx[1]) * 65536 + int(rx[2]) * 256 + int(rx[3])
		if rx.size() < need:
			break
		var body := rx.slice(4, need)
		rx = rx.slice(need)
		var msg: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(msg) == TYPE_DICTIONARY:
			_enqueue(c["peer"], msg)
	c["rx"] = rx


# ---------- 串行请求队列（支持 await 的工具串行执行，多客户端互不交叉） ----------

func _enqueue(peer, msg: Dictionary) -> void:
	if _queue.size() >= MAX_QUEUE:
		_send(peer, {"jsonrpc": "2.0", "id": msg.get("id"), "error": {"code": -32002, "message": "runtime busy: queue full"}})
		return
	_queue.append({"peer": peer, "msg": msg})


func _pump_queue() -> void:
	if _busy or _queue.is_empty():
		return
	_busy = true
	var job: Dictionary = _queue.pop_front()
	var peer = job["peer"]
	var msg: Dictionary = job["msg"]
	var method := str(msg.get("method", ""))
	var mid = msg.get("id")
	var params: Variant = msg.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		params = {}
	if method == "initialize":
		_send(peer, {"jsonrpc": "2.0", "id": mid, "result": {
			"protocolVersion": "2025-03-26",
			"capabilities": {"tools": {"listChanged": false}},
			"serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION}}})
		_busy = false
		return
	if method == "tools/list":
		_send(peer, {"jsonrpc": "2.0", "id": mid, "result": {"tools": _schemas()}})
		_busy = false
		return
	if method != "tools/call":
		_send(peer, {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "unknown method: %s" % method}})
		_busy = false
		return
	var r: Dictionary = await _invoke(str(params.get("name", "")), params.get("arguments", {}))
	if r.get("ok", false):
		var content: Array = [{"type": "text", "text": str(r.get("text", "done"))}]
		for extra in r.get("extra", []):
			content.append({"type": "text", "text": str(extra)})
		_send(peer, {"jsonrpc": "2.0", "id": mid, "result": {"content": content, "isError": false}})
	else:
		_send(peer, {"jsonrpc": "2.0", "id": mid, "result": {
			"content": [{"type": "text", "text": str(r.get("error", "runtime tool failed"))}], "isError": true}})
	_busy = false


func _send(peer, obj: Dictionary) -> void:
	if peer == null:
		return
	var payload := JSON.stringify(obj).to_utf8_buffer()
	var out := PackedByteArray([
		(int(payload.size()) >> 24) & 0xFF, (int(payload.size()) >> 16) & 0xFF,
		(int(payload.size()) >> 8) & 0xFF, payload.size() & 0xFF])
	out.append_array(payload)
	var pr = peer.put_data(out)
	if typeof(pr) == TYPE_INT and int(pr) != 0:
		# 写失败：连接可能已断，下次 _process 会清理
		pass


func _schemas() -> Array:
	var f := FileAccess.open("res://addons/gmws_mcp/gmws_tools.json", FileAccess.READ)
	if f:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			parsed = (parsed as Dictionary).get("tools")
		if typeof(parsed) == TYPE_ARRAY:
			var out: Array = []
			for t in parsed:
				if typeof(t) == TYPE_DICTIONARY and RUNTIME_TOOLS.has(str(t.get("name", ""))):
					out.append(t)
			if not out.is_empty():
				return out
	return _fallback_schemas()


func _fallback_schemas() -> Array:
	var out: Array = []
	for n in RUNTIME_TOOLS:
		out.append({"name": n, "description": "GMWS runtime tool %s" % n,
			"inputSchema": {"type": "object", "properties": {}}})
	return out


# ---------- 工具分发 ----------

func _invoke(name: String, args: Variant) -> Dictionary:
	if typeof(args) != TYPE_DICTIONARY:
		args = {}
	var a: Dictionary = args
	match name:
		"runtime_status":
			return _status()
		"runtime_screenshot":
			return await _screenshot(a)
		"runtime_perf":
			return _perf()
		"runtime_tree":
			return _tree(a)
		"runtime_get":
			return _rt_get(a)
		"runtime_set":
			return _rt_set(a)
		"runtime_call":
			return _call(a)
		"runtime_eval":
			return _eval(a)
		"input_tap":
			return await _input_tap(a)
		"input_swipe":
			return await _input_swipe(a)
		"input_key":
			return await _input_key(a)
		_:
			return _fail("unknown runtime tool: %s" % name)


func _fail(s: String) -> Dictionary:
	return {"ok": false, "error": s}


func _ok(s: String) -> Dictionary:
	return {"ok": true, "text": s}


func _v2s(v: Variant) -> String:
	if v == null:
		return "null"
	match typeof(v):
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME:
			return str(v)
		_:
			return var_to_str(v)


# ---------- 运行时状态 ----------

func _status() -> Dictionary:
	var tree := get_tree()
	var scene := tree.current_scene
	var scene_path := ""
	var scene_cls := ""
	if scene != null:
		scene_path = str(scene.scene_file_path)
		scene_cls = scene.get_class()
	return _ok("run=%s pid=%d uptime=%.1fs fps=%d scene=%s (%s)" % [
		_run_stamp(), OS.get_process_id(), Time.get_unix_time_from_system() - _started_at,
		Engine.get_frames_per_second(), scene_path if scene_path != "" else "?", scene_cls if scene_cls != "" else "?"])


func _run_stamp() -> String:
	# 用进程启动时间当运行标识（编辑器侧 run_id 与之对应：取 >= 该时刻的最新日志）
	return "r%d" % int(_started_at)


# ---------- 截图 ----------

func _screenshot(a: Dictionary) -> Dictionary:
	var vp := get_viewport()
	if vp == null:
		return _fail("screenshot: 视口不可用")
	var tex: ViewportTexture = vp.get_texture()
	var img: Image = tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		return _fail("screenshot: 取不到游戏画面（headless 无渲染，或首帧未渲染；等一帧再试）")
	# crop（图像像素）
	var crop = a.get("crop", null)
	if typeof(crop) == TYPE_ARRAY and crop.size() == 4:
		var cx := int(crop[0])
		var cy := int(crop[1])
		var cw := int(crop[2])
		var ch := int(crop[3])
		cx = clampi(cx, 0, img.get_width() - 1)
		cy = clampi(cy, 0, img.get_height() - 1)
		cw = clampi(cw, 1, img.get_width() - cx)
		ch = clampi(ch, 1, img.get_height() - cy)
		img = img.get_region(Rect2i(cx, cy, cw, ch))
	# scale（0.05–1.0，按比例缩小）
	var scale := float(a.get("scale", 1.0))
	if scale > 0.0 and scale < 1.0:
		var nw := maxi(1, int(round(img.get_width() * scale)))
		var nh := maxi(1, int(round(img.get_height() * scale)))
		img.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
	var quality := int(a.get("quality", 0))  # >0 → JPEG
	var path := str(a.get("path", ""))
	var ts := int(Time.get_unix_time_from_system() * 1000.0)
	if path == "":
		path = "res://.gmws/shots/shot-%d.%s" % [ts, "jpg" if quality > 0 else "png"]
	elif not path.begins_with("res://") and not path.begins_with("/"):
		path = "res://" + path
	var abs_path := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var err := ERR_CANT_CREATE
	if quality > 0:
		err = img.save_jpg(abs_path, clampf(quality / 100.0, 0.01, 1.0) * 1.0)
	else:
		err = img.save_png(abs_path)
	if err != OK:
		return _fail("screenshot: 保存失败 %s (err %d)" % [abs_path, err])
	var bytes := FileAccess.get_file_as_bytes(abs_path)
	var r := _ok("saved %s (%dx%d, %d bytes)%s" % [abs_path,
		img.get_width(), img.get_height(), bytes.size(),
		" [res:// = %s]" % ProjectSettings.globalize_path("res://") if path.begins_with("res://") else ""])
	r["detail"] = {"path": path, "abs_path": abs_path, "width": img.get_width(), "height": img.get_height(), "bytes": bytes.size()}
	if bool(a.get("inline", false)):
		r["extra"] = [Marshalls.raw_to_base64(bytes)]
	return r


# ---------- 性能 ----------

func _sample_perf(delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	_perf_t.append(now)
	_perf_fps.append(float(Engine.get_frames_per_second()))
	_perf_process.append(float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0)
	_perf_physics.append(float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	# 保留最近 ~3 秒
	while _perf_t.size() > 240:
		_perf_t.pop_front()
		_perf_fps.pop_front()
		_perf_process.pop_front()
		_perf_physics.pop_front()


func _perf() -> Dictionary:
	var window := 3.0
	if not _perf_t.is_empty():
		var cut: float = float(_perf_t[-1]) - window
		var i := 0
		while i < _perf_t.size() and float(_perf_t[i]) < cut:
			i += 1
		_perf_t = _perf_t.slice(i)
		_perf_fps = _perf_fps.slice(i)
		_perf_process = _perf_process.slice(i)
		_perf_physics = _perf_physics.slice(i)
	var fps_now := float(Engine.get_frames_per_second())
	var lines: Array = []
	lines.append("fps now=%.1f" % fps_now)
	if not _perf_fps.is_empty():
		lines.append("fps avg=%.1f min=%.0f max=%.0f samples=%d" % [
			_avg(_perf_fps), _min(_perf_fps), _max(_perf_fps), _perf_fps.size()])
		lines.append("process_ms avg=%.2f max=%.2f | physics_ms avg=%.2f max=%.2f" % [
			_avg(_perf_process), _max(_perf_process), _avg(_perf_physics), _max(_perf_physics)])
	lines.append("mem static=%.1fMB peak=%.1fMB | nodes=%d nodes_orphan=%d objects=%d resources=%d" % [
		OS.get_static_memory_usage() / 1048576.0, OS.get_static_memory_peak_usage() / 1048576.0,
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))])
	lines.append("draw_calls=%d primitives=%d | video_mem=%.1fMB texture_mem=%.1fMB" % [
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0,
		float(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)) / 1048576.0])
	return _ok("\n".join(lines))


func _avg(arr: Array) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += float(v)
	return s / arr.size()


func _min(arr: Array) -> float:
	var m := INF
	for v in arr:
		m = minf(m, float(v))
	return m


func _max(arr: Array) -> float:
	var m := -INF
	for v in arr:
		m = maxf(m, float(v))
	return m


# ---------- 节点树 / 属性 / 调用 / 求值 ----------

func _find_node(path: String) -> Node:
	var t := get_tree()
	if path == "" or path == "." or path == "current_scene":
		return t.current_scene
	if path.begins_with("/root"):
		return t.root.get_node_or_null(path)
	if path.begins_with("/"):
		return t.root.get_node_or_null(path)
	var cs := t.current_scene
	if cs != null:
		var n := cs.get_node_or_null(path)
		if n != null:
			return n
	return t.root.get_node_or_null(path)


func _tree(a: Dictionary) -> Dictionary:
	var max_depth := int(a.get("max_depth", 5))
	var max_nodes := int(a.get("max_nodes", 400))
	var root := get_tree().root
	var out: Array = []
	var state := {"count": 0}
	_dump(root, root, out, 0, max_depth, max_nodes, state)
	if state["count"] >= max_nodes:
		out.append("… (truncated at %d nodes；可加 max_depth/max_nodes 或看具体子树)" % max_nodes)
	return _ok("\n".join(out))


func _dump(node: Node, root: Node, out: Array, depth: int, max_depth: int, max_nodes: int, state: Dictionary) -> void:
	if depth > max_depth or state["count"] >= max_nodes:
		return
	state["count"] += 1
	var path := "/root" if node == root else str(root.get_path_to(node))
	var extra := ""
	if node is Node2D:
		extra = " pos=%s" % str((node as Node2D).position)
	elif node is Control:
		extra = " rect=%s" % str((node as Control).get_rect())
		var sc = (node as Control).get_script()
		extra += ""
	var script = node.get_script()
	if script != null:
		extra += " script=%s" % str(script.resource_path)
	out.append("%s%s [%s] path=%s%s" % ["  ".repeat(depth), node.name, node.get_class(), path, extra])
	for c in node.get_children():
		_dump(c, root, out, depth + 1, max_depth, max_nodes, state)


func _rt_get(a: Dictionary) -> Dictionary:
	var path := str(a.get("path", ""))
	var node := _find_node(path)
	if node == null:
		return _fail("runtime_get: 节点不存在 %s（用 runtime_tree 看路径）" % path)
	var prop := str(a.get("property", ""))
	if prop != "":
		return _ok(_v2s(node.get(prop)))
	var lines: Array = []
	lines.append("path=%s class=%s" % [path if path != "" else "current_scene", node.get_class()])
	var sc = node.get_script()
	if sc != null:
		lines.append("script=%s" % str(sc.resource_path))
	if node is Node2D:
		lines.append("position=%s global_position=%s" % [str((node as Node2D).position), str((node as Node2D).global_position)])
	if node is Control:
		lines.append("position=%s size=%s visible=%s" % [str((node as Control).position), str((node as Control).size), str((node as Control).visible)])
	if node is Label or node is Button:
		lines.append("text=%s" % str(node.get("text")))
	# 脚本变量（HP/分数/状态等游戏状态都在这里）
	for pl in node.get_property_list():
		if (int(pl.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var pn := str(pl.get("name", ""))
			if pn == "":
				continue
			lines.append("%s=%s" % [pn, _v2s(node.get(pn))])
	return _ok("\n".join(lines))


func _rt_set(a: Dictionary) -> Dictionary:
	var path := str(a.get("path", ""))
	var node := _find_node(path)
	if node == null:
		return _fail("runtime_set: 节点不存在 %s" % path)
	var prop := str(a.get("property", ""))
	if prop == "":
		return _fail("runtime_set: 需要 property")
	var current: Variant = node.get(prop)
	node.set(prop, _coerce(current, a.get("value")))
	return _ok("set %s.%s = %s" % [path, prop, _v2s(node.get(prop))])


func _coerce(current: Variant, v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		if typeof(current) == TYPE_VECTOR2 and v.has("x") and v.has("y"):
			return Vector2(float(v["x"]), float(v["y"]))
		if typeof(current) == TYPE_VECTOR3 and v.has("x") and v.has("y") and v.has("z"):
			return Vector3(float(v["x"]), float(v["y"]), float(v["z"]))
		if typeof(current) == TYPE_COLOR and v.has("r") and v.has("g") and v.has("b"):
			return Color(float(v["r"]), float(v["g"]), float(v["b"]), float(v.get("a", 1.0)))
	if typeof(v) == TYPE_ARRAY:
		if typeof(current) == TYPE_VECTOR2 and v.size() >= 2:
			return Vector2(float(v[0]), float(v[1]))
		if typeof(current) == TYPE_VECTOR3 and v.size() >= 3:
			return Vector3(float(v[0]), float(v[1]), float(v[2]))
		if typeof(current) == TYPE_COLOR and v.size() >= 3:
			return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	if typeof(v) == TYPE_STRING and str(v).begins_with("res://"):
		if current == null or current is Resource:
			var r = load(str(v))
			if r != null:
				return r
	return v


func _call(a: Dictionary) -> Dictionary:
	var path := str(a.get("path", ""))
	var node := _find_node(path)
	if node == null:
		return _fail("runtime_call: 节点不存在 %s" % path)
	var method := str(a.get("method", ""))
	if method == "":
		return _fail("runtime_call: 需要 method")
	if not node.has_method(method):
		return _fail("runtime_call: %s 上无方法 %s" % [node.get_class(), method])
	var args: Array = []
	if typeof(a.get("args", [])) == TYPE_ARRAY:
		args = a.get("args", [])
	var res: Variant = node.callv(method, args)
	return _ok("%s.%s() -> %s" % [path, method, _v2s(res)])


func _eval(a: Dictionary) -> Dictionary:
	var expr_s := str(a.get("expr", ""))
	if expr_s == "":
		return _fail("runtime_eval: 需要 expr")
	var ex := Expression.new()
	var perr := ex.parse(expr_s)
	if perr != OK:
		return _fail("runtime_eval: 解析失败: %s" % ex.get_error_text())
	var base: Object = null
	var p := str(a.get("path", ""))
	if p != "":
		base = _find_node(p)
	else:
		base = get_tree().current_scene
	var inputs: Array = []
	if typeof(a.get("args", [])) == TYPE_ARRAY:
		inputs = a.get("args", [])
	var out: Variant = ex.execute(inputs, base, false)
	if ex.has_execute_failed():
		return _fail("runtime_eval: 执行失败: %s" % ex.get_error_text())
	return _ok("%s -> %s" % [expr_s, _v2s(out)])


# ---------- 输入注入 ----------

func _to_screen(x: float, y: float, space: String) -> Vector2:
	# logical：游戏逻辑分辨率（canvas/设计坐标，如 360x640）；
	# window：屏幕/窗口像素坐标。
	if space == "window":
		return Vector2(x, y)
	var vp := get_viewport()
	var s := Vector2(x, y)
	if vp != null:
		var t := vp.get_final_transform()
		return t * s
	return s


func _screen_size() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return Vector2(0, 0)


func _window_size() -> Vector2:
	var w := DisplayServer.window_get_size()
	if w.x <= 0 or w.y <= 0:
		var vp := get_viewport()
		if vp != null:
			return vp.get_visible_rect().size
	return Vector2(w)


func _input_tap(a: Dictionary) -> Dictionary:
	var space := str(a.get("space", "logical"))
	var p := _to_screen(float(a.get("x", 0)), float(a.get("y", 0)), space)
	var hold := clampf(float(a.get("hold_ms", 60)) / 1000.0, 0.0, 5.0)
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.position = p
	touch.pressed = true
	Input.parse_input_event(touch)
	if hold > 0.0:
		await get_tree().create_timer(hold).timeout
	var touch2 := InputEventScreenTouch.new()
	touch2.index = 0
	touch2.position = p
	touch2.pressed = false
	Input.parse_input_event(touch2)
	return _ok("tap dispatched at screen=%s (logical=%s, space=%s); events: ScreenTouch down/up" % [str(p), a.get("x", 0), space])


func _input_swipe(a: Dictionary) -> Dictionary:
	var space := str(a.get("space", "logical"))
	var p0 := _to_screen(float(a.get("x1", 0)), float(a.get("y1", 0)), space)
	var p1 := _to_screen(float(a.get("x2", 0)), float(a.get("y2", 0)), space)
	var duration := clampf(float(a.get("duration_ms", 300)) / 1000.0, 0.05, 10.0)
	var steps := clampi(int(a.get("steps", 10)), 2, 60)
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p0
	down.pressed = true
	Input.parse_input_event(down)
	var prev := p0
	for i in range(1, steps + 1):
		await get_tree().create_timer(duration / steps).timeout
		var t := float(i) / float(steps)
		var pos := p0.lerp(p1, t)
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = pos
		drag.relative = pos - prev
		Input.parse_input_event(drag)
		prev = pos
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = p1
	up.pressed = false
	Input.parse_input_event(up)
	return _ok("swipe dispatched %s -> %s (%dms, %d steps)" % [str(p0), str(p1), int(duration * 1000.0), steps])


func _input_key(a: Dictionary) -> Dictionary:
	var action := str(a.get("action", ""))
	var key := str(a.get("key", ""))
	var hold_ms := int(a.get("hold_ms", 80))
	if action != "":
		if a.has("pressed"):
			# 显式指定按下/抬起：pressed=true 且 hold_ms=0 → 保持按住；pressed=false → 抬起
			var want := bool(a.get("pressed", true))
			_send_action(action, want)
			if want and hold_ms > 0:
				await get_tree().create_timer(hold_ms / 1000.0).timeout
				_send_action(action, false)
				return _ok("action %s press+release (%dms)" % [action, hold_ms])
			return _ok("action %s %s" % [action, "pressed (held)" if want else "released"])
		_send_action(action, true)
		if hold_ms > 0:
			await get_tree().create_timer(hold_ms / 1000.0).timeout
			_send_action(action, false)
		return _ok("action %s press%s" % [action, "+release (%dms)" % hold_ms if hold_ms > 0 else " (held)"])
	if key == "":
		return _fail("input_key: 需要 key（如 \"J\"）或 action（如 \"ui_accept\"）")
	var code := OS.find_keycode_from_string(key)
	if code == 0:
		return _fail("input_key: 无法识别按键 %s（可传 action，或 Godot 键名如 Space/Enter）" % key)
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	if hold_ms > 0:
		await get_tree().create_timer(hold_ms / 1000.0).timeout
		var ev2 := InputEventKey.new()
		ev2.keycode = code
		ev2.physical_keycode = code
		ev2.pressed = false
		Input.parse_input_event(ev2)
	return _ok("key %s (code %d) press%s" % [key, code, "+release (%dms)" % hold_ms if hold_ms > 0 else " (held)"])


func _send_action(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)
