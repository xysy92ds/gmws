@tool
class_name GmwsMcpServer
extends Node
## GMWS 设备侧 MCP 服务：TCP + 4B 大端长度前缀 + UTF-8 JSON（JSON-RPC 2.0 的 MCP tools 子集）。
## 单连接独占（ADR-004）；帧协议三方一致（cloud/agent、tests/mock_editor.py），schema 单一真相源
## 为仓库根 schemas/gmws_tools.json（本目录内嵌一份，CI 字节级同步校验）。

const PROTOCOL_VERSION := "2025-03-26"
const SERVER_NAME := "gmws-mcp"
const SERVER_VERSION := "0.1.0"
const DEFAULT_PORT := 8765

var _sock: PacketPeerTCP
var _client: PacketPeerTCP
var _rx := PackedByteArray()
var _tools: GmwsTools
var _started := false
var _start_ms := 0
var _port := DEFAULT_PORT


func start(port: int = DEFAULT_PORT) -> Error:
	if _started:
		return OK
	_port = port
	_sock = PacketPeerTCP.new()
	var err := _sock.listen(port)
	if err != OK:
		_sock = null
		return err
	_tools = GmwsTools.new()
	_tools.configure(_port, Time.get_ticks_msec())
	_start_ms = Time.get_ticks_msec()
	_started = true
	return OK


func stop() -> void:
	_started = false
	if _client:
		_client.close()
		_client = null
	if _sock:
		_sock.close()
		_sock = null


func _process(_delta: float) -> void:
	if not _started or _sock == null:
		return
	if _sock.get_available_connection_count() > 0:
		var incoming := _sock.get_available_connection()
		if _client:
			_client.close()
		_client = incoming
		print("[gmws-mcp] client connected")
	if _client and _client.get_available_bytes() > 0:
		var got := _client.get_data(_rx, 65536)
		if got > 0:
			_rx.append_array(got)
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
			var r := _tools.call(str(params.get("name", "")), params.get("arguments", {}))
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
	_client.put_data(out)
