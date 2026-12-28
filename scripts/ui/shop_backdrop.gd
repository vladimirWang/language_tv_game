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
	# 一体式大操作台：台面 + 左侧木质柜体（logo/店名） + 右侧透明甜品柜（蛋糕）
	draw_style_box(UiKit.flat(Color("EFD3AE"), 14), Rect2(120, 462, 1150, 18))
	draw_style_box(UiKit.flat(Color("B98055"), 20), Rect2(120, 476, 1150, 152))
	# 左侧木质挡板
	draw_style_box(UiKit.flat(Color("CE9463"), 14), Rect2(132, 488, 452, 128))
	for index in 2:
		draw_line(Vector2(140, 522 + index * 44), Vector2(576, 522 + index * 44), Color(0.62, 0.4, 0.27, 0.3), 3.0)
	# 柜台 logo 与店名
	draw_circle(Vector2(386, 556), 19, Color("FFF1DC"))
	draw_circle(Vector2(386, 556), 13, Color("8A5A3B"))
	draw_arc(Vector2(386, 556), 7.5, 0.0, TAU, 16, Color("FFF1DC"), 2.0)
	draw_string(ThemeDB.fallback_font, Vector2(414, 565), "malcom's cafe", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("FFF1DC"))
	# 右侧透明甜品柜（内嵌在柜体中）
	draw_style_box(UiKit.flat(Color(0.9, 0.96, 0.99, 0.92), 14, Color("FFF1DC"), 4), Rect2(602, 486, 656, 132))
	_draw_cakes(Rect2(610, 490, 640, 124))
	draw_line(Vector2(610, 494), Vector2(1248, 494), Color(1, 1, 1, 0.75), 3.0)
	draw_line(Vector2(612, 496), Vector2(620, 610), Color(1, 1, 1, 0.35), 4.0)
	# 台面上的咖啡机、小票、杯子
	draw_style_box(UiKit.flat(Color("4A3A33"), 14), Rect2(392, 396, 104, 66))
	draw_style_box(UiKit.flat(Color("6D5A50"), 10), Rect2(404, 406, 80, 28))
	draw_circle(Vector2(444, 440), 9, Color("F2C9A0"))
	draw_rect(Rect2(432, 450, 26, 10), Color("2F2320"))
	draw_style_box(UiKit.flat(Color("FFFFFF"), 6), Rect2(512, 422, 58, 40))
	for index in 3:
		draw_line(Vector2(520, 432 + index * 10), Vector2(562, 432 + index * 10), Color(0.7, 0.7, 0.7), 3.0)
	draw_style_box(UiKit.flat(Color("FFFFFF"), 8), Rect2(468, 426, 34, 36))
	draw_style_box(UiKit.flat(Color("F7B6C2"), 8), Rect2(440, 430, 30, 32))

func _draw_cakes(area: Rect2) -> void:
	var base_y := area.position.y + area.size.y - 8
	var step := area.size.x / 6.0
	for index in 6:
		var center := Vector2(area.position.x + step * (index + 0.5), base_y)
		match index % 6:
			0:
				# 圆形奶油蛋糕 + 樱桃
				draw_rect(Rect2(center.x - 17, center.y - 24, 34, 24), Color("FFF4E2"))
				draw_rect(Rect2(center.x - 17, center.y - 24, 34, 8), Color("F6D9C0"))
				draw_circle(Vector2(center.x, center.y - 28), 4, Color("E8607A"))
			1:
				# 三角切片蛋糕
				draw_colored_polygon(PackedVector2Array([
					Vector2(center.x - 18, center.y), Vector2(center.x + 18, center.y),
					Vector2(center.x + 2, center.y - 28)
				]), Color("F3C9A6"))
				draw_line(Vector2(center.x - 12, center.y - 10), Vector2(center.x + 12, center.y - 10), Color("E8607A"), 3.0)
			2:
				# 纸杯蛋糕
				draw_rect(Rect2(center.x - 12, center.y - 16, 24, 16), Color("E7B98F"))
				draw_circle(Vector2(center.x, center.y - 20), 12, Color("FFD9E4"))
				draw_circle(Vector2(center.x, center.y - 30), 3.5, Color("E8607A"))
			3:
				# 马卡龙
				draw_circle(Vector2(center.x, center.y - 18), 13, Color("CBE7D3"))
				draw_circle(Vector2(center.x, center.y - 8), 13, Color("CBE7D3"))
				draw_rect(Rect2(center.x - 13, center.y - 15, 26, 6), Color("FFF4E2"))
			4:
				# 甜甜圈
				draw_circle(Vector2(center.x, center.y - 14), 14, Color("F0C9A6"))
				draw_circle(Vector2(center.x, center.y - 14), 5, Color(0.9, 0.96, 0.99, 0.9))
				draw_line(Vector2(center.x - 8, center.y - 22), Vector2(center.x + 6, center.y - 24), Color("E8607A"), 3.0)
			_:
				# 果塔
				draw_circle(Vector2(center.x, center.y - 8), 15, Color("E9C08A"))
				draw_circle(Vector2(center.x, center.y - 10), 11, Color("FBE7C6"))
				draw_circle(Vector2(center.x - 4, center.y - 12), 3, Color("8FB7E0"))
				draw_circle(Vector2(center.x + 4, center.y - 9), 3, Color("E8607A"))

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
	for board_index in 2:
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
