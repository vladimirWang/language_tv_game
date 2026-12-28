class_name CustomerView
extends Control
## Q 版店主（男生）：纯绘制 + 轻量呼吸动画。mood: idle / waiting / happy。

const SKIN := Color("FBD3AE")
const HAIR := Color("5B3A29")

var mood := "idle"
var body_color: Color = UiKit.MINT
var _time := 0.0

func _init(color: Color = UiKit.MINT) -> void:
	body_color = color
	custom_minimum_size = Vector2(200, 300)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_mood(value: String) -> void:
	mood = value
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	var side := minf(size.x / 100.0, size.y / 150.0)
	if side <= 0.0:
		return
	var offset := Vector2((size.x - 100.0 * side) * 0.5, size.y - 150.0 * side)
	draw_set_transform(offset, 0.0, Vector2.ONE * side)

	var bob := sin(_time * 2.4) * 1.5
	if mood == "happy":
		bob = -absf(sin(_time * 6.0)) * 5.0
	draw_set_transform(offset + Vector2(0, bob), 0.0, Vector2.ONE * side)

	var happy := mood == "happy"
	# 影子
	_ellipse(Vector2(50, 146 - bob), 32, 7, Color(0, 0, 0, 0.12))
	# 腿和鞋
	_box(Rect2(38, 112, 11, 26), SKIN, 4)
	_box(Rect2(51, 112, 11, 26), SKIN, 4)
	_box(Rect2(34, 136, 17, 9), Color("6B4A34"), 4)
	_box(Rect2(49, 136, 17, 9), Color("6B4A34"), 4)
	# 身体
	_box(Rect2(26, 74, 48, 46), body_color, 16)
	_box(Rect2(36, 84, 28, 30), Color("FFFFFF"), 10)
	# 手臂
	if happy:
		_box(Rect2(14, 66, 10, 26), SKIN, 5)
		_box(Rect2(76, 66, 10, 26), SKIN, 5)
	else:
		_box(Rect2(20, 80, 10, 24), SKIN, 5)
		_box(Rect2(70, 80, 10, 24), SKIN, 5)
	# 短发（男生）
	draw_circle(Vector2(50, 52), 25, HAIR)
	draw_circle(Vector2(28, 57), 7, HAIR)
	draw_circle(Vector2(72, 57), 7, HAIR)
	# 脸
	draw_circle(Vector2(50, 60), 21, SKIN)
	# 斜刘海
	draw_colored_polygon(PackedVector2Array([
		Vector2(30, 45), Vector2(70, 45), Vector2(63, 55), Vector2(49, 49), Vector2(36, 56)
	]), HAIR)
	# 眼睛
	if happy:
		draw_arc(Vector2(42, 58), 4.5, PI, TAU, 10, UiKit.DARK, 2.5, true)
		draw_arc(Vector2(58, 58), 4.5, PI, TAU, 10, UiKit.DARK, 2.5, true)
	else:
		draw_circle(Vector2(42, 58), 3.2, UiKit.DARK)
		draw_circle(Vector2(58, 58), 3.2, UiKit.DARK)
	# 腮红与嘴
	draw_circle(Vector2(35, 66), 4, Color(0.97, 0.62, 0.66, 0.75))
	draw_circle(Vector2(65, 66), 4, Color(0.97, 0.62, 0.66, 0.75))
	if happy:
		draw_arc(Vector2(50, 66), 7, 0.15, PI - 0.15, 14, UiKit.DARK, 2.5, true)
	else:
		draw_arc(Vector2(50, 67), 5, 0.25, PI - 0.25, 12, UiKit.DARK, 2.2, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _box(rect: Rect2, color: Color, radius: float) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(int(radius))
	draw_style_box(box, rect)

func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 24:
		var angle := TAU * float(index) / 24.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	draw_colored_polygon(points, color)
