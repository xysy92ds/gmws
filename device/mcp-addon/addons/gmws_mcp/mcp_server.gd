@tool
class_name GmwsMcpServer
extends Node
## GMWS 设备侧 MCP 服务：TCP + 4B 大端长度前缀 + UTF-8 JSON（JSON-RPC 2.0 的 MCP tools 子集）。
## 单连接独占（ADR-004）；帧协议三方一致（cloud/agent、tests/mock_editor.py），
## schema 单一真相源为仓库根 schemas/gmws_tools.json（本目录内嵌一份，CI 字节级同步校验）。
##
## 版本自适应传输（ADR-009）：
## - Godot 4.8 起网络类重写：TCPServer + StreamPeerTCP（get_data 返回 [err, bytes] 数组，
##   无 close()，用 disconnect_from_host）；
## - Godot ≤4.7：PacketPeerTCP（get_data(dest, len) 返回 int，有 close()）。
## 运行时按 ClassDB.class_exists("TCPServer") 选择，两种版本行为一致。

const PROTOCOL_VERSION := "2025-03-26"
const SERVER_NAME := "gmws-mcp"
const SERVER_VERSION := "0.1.0"
const DEFAULT_PORT := 8765

var _server = null   # TCPServer (4.8+) 或 PacketPeerTCP (<=4.7)
var _client = null   # StreamPeerTCP (4.8+) 或 PacketPeerTCP (<=4.7)
var _rx := PackedByteArray()
var _tools = null  # GmwsTools 实例；动态调用避免 parse 期类名解析顺序问题（ADR-009）
var _is_v48 := false
var _started := false
var _start_ms := 0
var _port := DEFAULT_PORT


func start(port: int = DEFAULT_PORT) -> Error:
	if _started:
		return OK
	_port = port
	_is_v48 = ClassDB.class_exists("TCPServer")
	if _is_v48:
		_server = ClassDB.instantiate("TCPServer")
	else:
		_server = ClassDB.instantiate("PacketPeerTCP")  # <=4.7 专用；4.8 不会执行到此
	var err = _server.listen(port)
	if int(err) != 0:
		push_error("[gmws-mcp] listen(%d) failed: %s" % [port, str(err)])
		_server = null
		return int(err)
	_tools = GmwsTools.new()
	_tools.configure(_port, Time.get_ticks_msec())
	_start_ms = Time.get_ticks_msec()
	_started = true
	return OK


func stop() -> void:
	_started = false
	if _client != null:
		_close_client()
		_client = null
	if _server != null:
		if _is_v48:
			_server.stop()
		else:
			_server.close()
		_server = null


func _close_client() -> void:
	if _client == null:
		return
	if _is_v48:
		_client.disconnect_from_host()
	else:
		_client.close()


func _process(_delta: float) -> void:
	if not _started or _server == null:
		return
	if _is_v48:
		_pump_v48()
	else:
		_pump_legacy()


func _pump_v48() -> void:
	# ADR-004：新连接挤掉旧连接。M2 实机发现：旧客户端断开后 get_status 未及时变化，
	# 若只在 _client==null 时 accept，服务会永久卡在旧连接上 → 改为只要有新连接就替换。
	if _server.is_connection_available():
		if _client != null:
			_close_client()
		_client = _server.take_connection()
		print("[gmws-mcp] client connected (v48 transport)")
		_rx = PackedByteArray()
		return
	if _client == null:
		return
	# 连接断开检测（StreamPeerTCP 无 close()，用 get_status）
	if int(_client.get_status()) != 2:  # 2 = CONNECTED（4.8 Status 枚举）
		_client = null
		_rx = PackedByteArray()
		return
	var avail := int(_client.get_available_bytes())
	if avail > 0:
		var g: Array = _client.get_data(avail)
		if int(g[0]) == 0:
			_rx.append_array(g[1])
			_process_frames()


func _pump_legacy() -> void:
	if _server.get_available_connection_count() > 0:
		var incoming = _server.get_available_connection()
		if _client != null:
			_close_client()
		_client = incoming
		_rx = PackedByteArray()
		print("[gmws-mcp] client connected (legacy transport)")
		return
	if _client != null:
		if int(_client.get_status()) != 2:  # 旧版 PacketPeerTCP Status：2 = CONNECTED
			_client = null
			_rx = PackedByteArray()
			return
		var got = _client.get_data(_rx, 65536)
		if int(got) > 0:
			_process_frames()


func _process_frames() -> void:
	while _rx.size() >= 4:
		var need := 4 + int(_rx[0]) * 16777216 + int(_rx[1]) * 65536 + int(_rx[2]) * 256 + int(_rx[3])
		if _rx.size() < need:
			break
		var body := _rx.slice(4, need)
		_rx = _rx.slice(need)
		var msg: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(msg) != TYPE_DICTIONARY:
			_send({"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": "invalid JSON frame"}})
			continue
		_handle(msg)


func _handle(msg: Dictionary) -> void:
	var mid := msg.get("id")
	var method := str(msg.get("method", ""))
	var params: Variant = msg.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		params = {}
	var resp: Variant
	match method:
		"initialize":
			resp = {"jsonrpc": "2.0", "id": mid, "result": {
				"protocolVersion": PROTOCOL_VERSION,
				"capabilities": {"tools": {"listChanged": false}},
				"serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION}}}
		"tools/list":
			resp = {"jsonrpc": "2.0", "id": mid, "result": {"tools": _tools.schemas()}}
		"tools/call":
			var r = _tools.invoke(str(params.get("name", "")), params.get("arguments", {}))
			if typeof(r) != TYPE_DICTIONARY:
				r = {"ok": false, "error": "internal: bad tool result"}
			if r.get("ok", false):
				var content: Array = []
				content.append({"type": "text", "text": str(r.get("text", "done"))})
				for extra in r.get("extra", []):
					content.append({"type": "text", "text": str(extra)})
				resp = {"jsonrpc": "2.0", "id": mid, "result": {"content": content, "isError": false}}
			else:
				resp = {"jsonrpc": "2.0", "id": mid, "result": {
					"content": [{"type": "text", "text": str(r.get("error", "tool failed"))}],
					"isError": true}}
		_:
			resp = {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "unknown method: %s" % method}}
	_send(resp)


func _send(obj: Dictionary) -> void:
	if _client == null:
		return
	var payload := JSON.stringify(obj).to_utf8_buffer()
	var out := PackedByteArray([
		(int(payload.size()) >> 24) & 0xFF,
		(int(payload.size()) >> 16) & 0xFF,
		(int(payload.size()) >> 8) & 0xFF,
		payload.size() & 0xFF,
	])
	out.append_array(payload)
	if _is_v48:
		# M2 实机发现：4.8 桌面构建 put_data 返回 [err, sent] 数组，Android 构建返回 Error(int)。
		# 用无类型接收并两种都处理，避免 "assign int to Array" 崩溃。
		var pr = _client.put_data(out)
		if typeof(pr) == TYPE_ARRAY:
			if int(pr[0]) != 0:
				push_warning("[gmws-mcp] put_data err=%s" % str(pr[0]))
		elif typeof(pr) == TYPE_INT and int(pr) != 0:
			push_warning("[gmws-mcp] put_data err=%d" % int(pr))
	else:
		_client.put_data(out)
