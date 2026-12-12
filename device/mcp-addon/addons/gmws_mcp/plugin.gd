@tool
extends EditorPlugin
## GMWS MCP 插件入口：enable 后在编辑器内起 TCP 服务（mcp_server.gd）。
## 端口：环境变量 GMWS_MCP_PORT，缺省 8765（ADR-002 零 ADB 主线的手机内端口）。

var _node: GmwsMcpServer = null


func _enter_tree() -> void:
	_node = GmwsMcpServer.new()
	add_child(_node)
	var port_s := OS.get_environment("GMWS_MCP_PORT")
	var port := int(port_s) if port_s != "" else GmwsMcpServer.DEFAULT_PORT
	var err := _node.start(port)
	if err == OK:
		print("[gmws-mcp] listening on 127.0.0.1:%d" % port)
	else:
		push_error("[gmws-mcp] listen(%d) failed: %s (err %d)" % [port, error_string(err), err])


func _exit_tree() -> void:
	if _node:
		_node.stop()
		remove_child(_node)
		_node = null
