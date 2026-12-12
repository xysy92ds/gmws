extends Node

## GMWS 参考工程主脚本：运行后向日志写一行（logs_tail 可读）。
func _ready() -> void:
	print("[gmws] hello from ", name)
