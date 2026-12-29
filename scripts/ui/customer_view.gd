class_name CustomerView
extends Control
## Q 版小人：顾客与店主共用一套绘制，按 variant 换肤色、发色、发型与衣服配色。
## mood: idle / waiting / happy / walking；shopkeeper=true 时穿围裙（店主/营业员）。

const VARIANTS := [
	{"skin": Color("FBD3AE"), "hair": Color("5B3A29"), "body": Color("8FD3B6"), "style": "short"},
	{"skin": Color("F7C59F"), "hair": Color("2F2A28"), "body": Color("F7A072"), "style": "bun"},
	{"skin": Color("FFDCC0"), "hair": Color("C97B4A"), "body": Color("9AD2E8"), "style": "long"},
	{"skin": Color("E8B98E"), "hair": Color("3B2F2A"), "body": Color("FFC94A"), "style": "cap"},
	{"skin": Color("FBD3AE"), "hair": Color("7A4A2B"), "body": Color("F7B6C2"), "style": "ponytail"},
]

var mood := "idle"
var shopkeeper := false
var variant := 0
## 只画头部（气泡里显示"正在说话的顾客"）。
var portrait := false

var skin_color: Color = Color("FBD3AE")
var hair_color: Color = Color("5B3A29")
var body_color: Color = Color("8FD3B6")
var hair_style := "short"

var _time := 0.0

func _init(variant_index: int = 0) -> void:
	custom_minimum_size = Vector2(200, 300)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_variant(variant_index)

## 换形象（肤色/发色/发型/衣服）。
func set_variant(variant_index: int) -> void:
	variant = wrapi(variant_index, 0, VARIANTS.size())
	var data: Dictionary = VARIANTS[variant]
	skin_color = data["skin"]
	hair_color = data["hair"]
	body_color = data["body"]
	hair_style = str(data["style"])
	queue_redraw()

func set_mood(value: String) -> void:
	mood = value
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	if portrait:
		_draw_portrait()
		return
	var side := minf(size.x / 100.0, size.y / 150.0)
	if side <= 0.0:
		return
	var offset := Vector2((size.x - 100.0 * side) * 0.5, size.y - 150.0 * side)

	var bob := sin(_time * 2.4) * 1.5
	if mood == "happy":
		bob = -absf(sin(_time * 6.0)) * 5.0
	elif mood == "walking":
		bob = -absf(sin(_time * 9.0)) * 4.0
	draw_set_transform(offset + Vector2(0, bob), 0.0, Vector2.ONE * side)

	var happy := mood == "happy"
	var walking := mood == "walking"
	var step := sin(_time * 9.0) * 3.0
	# 影子
	_ellipse(Vector2(50, 146 - bob), 32, 7, Color(0, 0, 0, 0.12))
	# 腿和鞋（走路时前后摆）
	_box(Rect2(38 + step, 112, 11, 26), skin_color, 4)
	_box(Rect2(51 - step, 112, 11, 26), skin_color, 4)
	_box(Rect2(34 + step, 136, 17, 9), Color("6B4A34"), 4)
	_box(Rect2(49 - step, 136, 17, 9), Color("6B4A34"), 4)
	# 身体
	_box(Rect2(26, 74, 48, 46), body_color, 16)
	if shopkeeper:
		_draw_apron()
	else:
		_box(Rect2(36, 84, 28, 30), Color("FFFFFF"), 10)
	# 手臂
	if happy:
		_box(Rect2(14, 66, 10, 26), skin_color, 5)
		_box(Rect2(76, 66, 10, 26), skin_color, 5)
	elif walking:
		_box(Rect2(20, 80 + step, 10, 24), skin_color, 5)
		_box(Rect2(70, 80 - step, 10, 24), skin_color, 5)
	else:
		_box(Rect2(20, 80, 10, 24), skin_color, 5)
		_box(Rect2(70, 80, 10, 24), skin_color, 5)
	_draw_head(happy)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## 头像模式：把头部放大填满控件（气泡里显示正在说话的顾客）。
func _draw_portrait() -> void:
	var region := Rect2(20, 24, 64, 64)
	var scale := minf(size.x / region.size.x, size.y / region.size.y)
	if scale <= 0.0:
		return
	var offset := (size - region.size * scale) * 0.5 - region.position * scale
	draw_set_transform(offset, 0.0, Vector2(scale, scale))
	_draw_head(mood == "happy")
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## 头部：头发 + 脸 + 刘海 + 眼睛 + 腮红与嘴。
func _draw_head(happy: bool) -> void:
	_draw_hair()
	draw_circle(Vector2(50, 60), 21, skin_color)
	draw_colored_polygon(PackedVector2Array([
		Vector2(30, 45), Vector2(70, 45), Vector2(63, 55), Vector2(49, 49), Vector2(36, 56)
	]), hair_color)
	if happy:
		draw_arc(Vector2(42, 58), 4.5, PI, TAU, 10, UiKit.DARK, 2.5, true)
		draw_arc(Vector2(58, 58), 4.5, PI, TAU, 10, UiKit.DARK, 2.5, true)
	else:
		draw_circle(Vector2(42, 58), 3.2, UiKit.DARK)
		draw_circle(Vector2(58, 58), 3.2, UiKit.DARK)
	draw_circle(Vector2(35, 66), 4, Color(0.97, 0.62, 0.66, 0.75))
	draw_circle(Vector2(65, 66), 4, Color(0.97, 0.62, 0.66, 0.75))
	if happy:
		draw_arc(Vector2(50, 66), 7, 0.15, PI - 0.15, 14, UiKit.DARK, 2.5, true)
	else:
		draw_arc(Vector2(50, 67), 5, 0.25, PI - 0.25, 12, UiKit.DARK, 2.2, true)

## 发型：短发 / 丸子头 / 长发 / 鸭舌帽 / 马尾。
func _draw_hair() -> void:
	draw_circle(Vector2(50, 52), 25, hair_color)
	match hair_style:
		"bun":
			draw_circle(Vector2(50, 23), 11, hair_color)
			draw_circle(Vector2(28, 57), 7, hair_color)
			draw_circle(Vector2(72, 57), 7, hair_color)
		"long":
			_box(Rect2(19, 46, 15, 54), hair_color, 8)
			_box(Rect2(66, 46, 15, 54), hair_color, 8)
			draw_circle(Vector2(28, 57), 7, hair_color)
			draw_circle(Vector2(72, 57), 7, hair_color)
		"cap":
			draw_circle(Vector2(28, 57), 7, hair_color)
			draw_circle(Vector2(72, 57), 7, hair_color)
			_box(Rect2(27, 33, 46, 19), Color("E4572E"), 10)
			_box(Rect2(70, 43, 16, 7), Color("E4572E"), 3)
		"ponytail":
			draw_circle(Vector2(77, 62), 10, hair_color)
			draw_circle(Vector2(28, 57), 7, hair_color)
			draw_circle(Vector2(72, 57), 7, hair_color)
		_:
			draw_circle(Vector2(28, 57), 7, hair_color)
			draw_circle(Vector2(72, 57), 7, hair_color)

## 店主围裙：白色围裙 + 肩带 + 店标，和顾客的 T 恤区分开。
func _draw_apron() -> void:
	_box(Rect2(31, 86, 38, 36), Color("FFFBF2"), 9)
	_box(Rect2(43, 78, 14, 12), Color("FFFBF2"), 5)
	draw_line(Vector2(38, 90), Vector2(33, 76), Color("FFFBF2"), 3.5)
	draw_line(Vector2(62, 90), Vector2(67, 76), Color("FFFBF2"), 3.5)
	draw_circle(Vector2(50, 104), 4.5, UiKit.COFFEE)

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
