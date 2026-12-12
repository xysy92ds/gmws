extends Node2D

## 接豆豆：滑动接豆子，漏 3 个结束，点一下重开（手机触控 + 桌面鼠标通用）
const W := 360.0
const H := 640.0
var paddle_x := 180.0
var paddle_w := 90.0
var balls: Array = []  # 每个：{x, y, vy, r}
var score := 0
var lives := 3
var over := false
var _label_score: Label
var _label_hint: Label
var _spawn_t := 0.0


func _ready() -> void:
	_label_score = get_node_or_null("ScoreLabel")
	_label_hint = get_node_or_null("HintLabel")
	_update_ui()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.pressed and over:
			_restart()
		return
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		paddle_x = clampf(event.position.x, paddle_w * 0.5, W - paddle_w * 0.5)


func _process(delta: float) -> void:
	if over:
		return
	_spawn_t += delta
	if _spawn_t > 0.8:
		_spawn_t = 0.0
		balls.append({
			"x": randf_range(40.0, W - 40.0),
			"y": -20.0,
			"vy": randf_range(120.0, 220.0),
			"r": randf_range(10.0, 18.0),
		})
	var i := balls.size() - 1
	while i >= 0:
		var b: Dictionary = balls[i]
		b["y"] = float(b["y"]) + float(b["vy"]) * delta
		var caught := float(b["y"]) > H - 40.0 and float(b["y"]) < H - 10.0 \
			and absf(float(b["x"]) - paddle_x) < paddle_w * 0.5
		if caught:
			score += 1
			balls.remove_at(i)
			_update_ui()
		elif float(b["y"]) > H:
			lives -= 1
			balls.remove_at(i)
			_update_ui()
			if lives <= 0:
				over = true
				_update_ui()
				print("[demo] game over, score=", score)
		i -= 1
	queue_redraw()


func _update_ui() -> void:
	if _label_score:
		_label_score.text = "分数 %d   生命 %d" % [score, lives]
	if _label_hint:
		_label_hint.text = "游戏结束 · 点击重开" if over else "滑动接住豆子"


func _restart() -> void:
	score = 0
	lives = 3
	balls.clear()
	over = false
	_spawn_t = 0.0
	_update_ui()
	print("[demo] restarted")
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.06, 0.08, 0.12))
	draw_rect(Rect2(paddle_x - paddle_w * 0.5, H - 40.0, paddle_w, 12.0), Color(0.2, 0.8, 1.0))
	for b in balls:
		var bb: Dictionary = b
		draw_circle(Vector2(float(bb["x"]), float(bb["y"])), float(bb["r"]), Color(1.0, 0.65, 0.15))
