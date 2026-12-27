class_name ShopBackdrop
extends Control
## 咖啡店场景：墙面、地板、柜台、咖啡机、吊灯、绿植、货架木框。静态绘制一次，不做逐帧重绘。

func _init() -> void:
	custom_minimum_size = Vector2(1280, 720)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _draw() -> void:
	_draw_wall()
	_draw_floor()
	_draw_rug()
	_draw_counter()
	_draw_lamps()
	_draw_plant()
	_draw_shelves()

func _draw_wall() -> void:
	draw_rect(Rect2(0, 0, 1280, 560), Color("FFF1DC"))
	for index in range(0, 1280, 80):
		draw_rect(Rect2(index, 0, 40, 560), Color(1, 0.96, 0.9, 0.6))
	draw_rect(Rect2(0, 512, 1280, 10), Color("E2C6A6"))
	draw_rect(Rect2(0, 522, 1280, 46), Color("D9A066"))

func _draw_floor() -> void:
	draw_rect(Rect2(0, 568, 1280, 152), Color("C98B5E"))
	for index in range(0, 1280, 96):
		draw_line(Vector2(index, 568), Vector2(index - 40, 720), Color(0.72, 0.47, 0.3, 0.5), 3.0)
	draw_line(Vector2(0, 630), Vector2(1280, 630), Color(0.72, 0.47, 0.3, 0.35), 2.0)
	draw_rect(Rect2(0, 560, 1280, 10), Color("B87B4F"))

func _draw_rug() -> void:
	_ellipse(Vector2(280, 654), 250, 46, Color("E9AE93"))
	_ellipse(Vector2(280, 654), 220, 34, Color("F3C6AF"))
	_ellipse(Vector2(280, 654), 150, 20, Color("E9AE93"))

func _draw_counter() -> void:
	draw_style_box(UiKit.flat(Color("EFD3AE"), 18), Rect2(354, 376, 312, 44))
	draw_style_box(UiKit.flat(Color("B98055"), 26), Rect2(354, 404, 312, 196))
	draw_style_box(UiKit.flat(Color("CE9463"), 20), Rect2(372, 424, 276, 156))
	for index in 2:
		draw_line(Vector2(372, 452 + index * 96), Vector2(648, 452 + index * 96), Color(0.62, 0.4, 0.27, 0.5), 4.0)
	# 咖啡机（柜台左侧，气泡下方，两者不重叠）
	draw_style_box(UiKit.flat(Color("4A3A33"), 14), Rect2(392, 312, 104, 70))
	draw_style_box(UiKit.flat(Color("6D5A50"), 10), Rect2(404, 322, 80, 30))
	draw_circle(Vector2(444, 358), 10, Color("F2C9A0"))
	draw_rect(Rect2(430, 370, 28, 10), Color("2F2320"))
	# 收银小票
	draw_style_box(UiKit.flat(Color("FFFFFF"), 6), Rect2(596, 338, 58, 40))
	for index in 3:
		draw_line(Vector2(604, 348 + index * 10), Vector2(646, 348 + index * 10), Color(0.7, 0.7, 0.7), 3.0)
	# 柜台上的两个杯子
	draw_style_box(UiKit.flat(Color("FFFFFF"), 8), Rect2(512, 342, 34, 36))
	draw_style_box(UiKit.flat(Color("F7B6C2"), 8), Rect2(556, 346, 30, 32))

func _draw_lamps() -> void:
	for x in [262.0, 500.0]:
		draw_line(Vector2(x, 0), Vector2(x, 52), Color("6B4A34"), 4.0)
		draw_colored_polygon(PackedVector2Array([
			Vector2(x - 34, 78), Vector2(x + 34, 78), Vector2(x + 18, 48), Vector2(x - 18, 48)
		]), Color("F2A65A"))
		draw_circle(Vector2(x, 88), 10, Color("FFF3C4"))

func _draw_plant() -> void:
	draw_style_box(UiKit.flat(Color("CE7B52"), 12), Rect2(34, 486, 74, 74))
	for leaf in [
		Vector3(70, 452, 26), Vector3(46, 466, 20), Vector3(96, 466, 20),
		Vector3(58, 428, 18), Vector3(88, 430, 17)
	]:
		_ellipse(Vector2(leaf.x, leaf.y), leaf.z, leaf.z * 0.72, Color("7FB77E"))
	draw_rect(Rect2(60, 470, 18, 24), Color("6B4A34"))

func _draw_shelves() -> void:
	for board_index in 3:
		var top := 88.0 + board_index * 166.0
		draw_style_box(UiKit.flat(Color("F6DEBE"), 18, Color("D9A066"), 5), Rect2(590, top, 664, 158))
		draw_rect(Rect2(590, top + 146, 664, 12), Color("C08A56"))
		draw_line(Vector2(606, top + 14), Vector2(1238, top + 14), Color(0.85, 0.72, 0.58, 0.6), 3.0)

func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 30:
		var angle := TAU * float(index) / 30.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	draw_colored_polygon(points, color)
