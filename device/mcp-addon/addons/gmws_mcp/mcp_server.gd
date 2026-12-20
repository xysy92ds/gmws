@tool
class_name GmwsMcpServer
extends Node
## GMWS 设备侧 MCP 服务：TCP + 4B 大端长度前缀 + UTF-8 JSON（JSON-RPC 2.0 的 MCP tools 子集）。
## 多客户端并发（v0.2）：每个连接独立收发，不再互踢（反馈 C12）。
## schema 单一真相源为仓库根 schemas/gmws_tools.json（本目录内嵌一份，CI 字节级同步校验）。
##
## 版本自适应传输（ADR-009）：
## - Godot 4.8 起网络类重写：TCPServer + StreamPeerTCP（get_data 返回 [err, bytes] 数组，
##   无 close()，用 disconnect_from_host）；
## - Godot ≤4.7：PacketPeerTCP（get_data(dest, len) 返回 int，有 close()）。
## 运行时按 ClassDB.class_exists("TCPServer") 选择，两种版本行为一致。

const PROTOCOL_VERSION := "2025-03-26"
const SERVER_NAME := "gmws-mcp"
const SERVER_VERSION := "0.2.0"
const DEFAULT_PORT := 8765
const MAX_CLIENTS := 12

var _server = null
var _clients: Array = []   # [{peer, rx: PackedByteArray}]
var _tools = null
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
		_server = ClassDB.instantiate("PacketPeerTCP")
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
	for c in _clients:
		_close_peer(c["peer"])
	_clients.clear()
	if _server != null:
		if _is_v48:
			_server.stop()
		else:
			_server.close()
		_server = null


func _close_peer(peer) -> void:
	if peer == null:
		return
	if _is_v48:
		peer.disconnect_from_host()
	else:
		peer.close()


func _process(_delta: float) -> void:
	if not _started or _server == null:
		return
	_accept_clients()
	_read_clients()


func _accept_clients() -> void:
	if _is_v48:
		while _server.is_connection_available() and _clients.size() < MAX_CLIENTS:
			var p = _server.take_connection()
			if p != null:
				_clients.append({"peer": p, "rx": PackedByteArray()})
				print("[gmws-mcp] client connected (v48, %d total)" % _clients.size())
	else:
		while _server.get_available_connection_count() > 0 and _clients.size() < MAX_CLIENTS:
			var p2 = _server.get_available_connection()
			if p2 != null:
				_clients.append({"peer": p2, "rx": PackedByteArray()})
				print("[gmws-mcp] client connected (legacy, %d total)" % _clients.size())


func _read_clients() -> void:
	var i := _clients.size() - 1
	while i >= 0:
		var c: Dictionary = _clients[i]
		var peer = c["peer"]
		if int(peer.get_status()) != 2:  # 2 = CONNECTED
			_close_peer(peer)
			_clients.remove_at(i)
			i -= 1
			continue
		if _is_v48:
			var avail := int(peer.get_available_bytes())
			if avail > 0:
				var g: Array = peer.get_data(avail)
				if int(g[0]) == 0:
					var rx: PackedByteArray = c["rx"]
					rx.append_array(g[1])
					c["rx"] = rx
					_process_frames(c)
		else:
			var got = peer.get_data(c["rx"], 65536)
			if int(got) > 0:
				_process_frames(c)
		i -= 1


func _process_frames(c: Dictionary) -> void:
	var rx: PackedByteArray = c["rx"]
	while rx.size() >= 4:
		var need := 4 + int(rx[0]) * 16777216 + int(rx[1]) * 65536 + int(rx[2]) * 256 + int(rx[3])
		if rx.size() < need:
			break
		var body := rx.slice(4, need)
		rx = rx.slice(need)
		var msg: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(msg) != TYPE_DICTIONARY:
			_send(c["peer"], {"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": "invalid JSON frame"}})
			continue
		_handle(c["peer"], msg)
	c["rx"] = rx


func _handle(peer, msg: Dictionary) -> void:
	var mid = msg.get("id")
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
	_send(peer, resp)


func _send(peer, obj: Dictionary) -> void:
	if peer == null:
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
		var pr = peer.put_data(out)
		if typeof(pr) == TYPE_ARRAY:
			if int(pr[0]) != 0:
				push_warning("[gmws-mcp] put_data err=%s" % str(pr[0]))
		elif typeof(pr) == TYPE_INT and int(pr) != 0:
			push_warning("[gmws-mcp] put_data err=%d" % int(pr))
	else:
		peer.put_data(out)
