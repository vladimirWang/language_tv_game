class_name ItemIcon
extends Control
## 商品图标：全部用 _draw 画出来，不依赖美术资源，包体小、电视端加载快。
## 绘制在 100x100 的设计坐标里，按控件尺寸整体缩放。

const OUTLINE := Color("3E2C24")

var item_id: String = "":
	set(value):
		item_id = value
		queue_redraw()

## 后端配图；为空时用 _draw 里的本地矢量图兜底。
var texture: Texture2D = null:
	set(value):
		texture = value
		queue_redraw()

func _init(icon_id: String = "", size_px: int = 96) -> void:
	item_id = icon_id
	custom_minimum_size = Vector2(size_px, size_px)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var side := minf(size.x, size.y)
	if side <= 0.0:
		return
	var offset := (size - Vector2(side, side)) * 0.5
	draw_set_transform(offset, 0.0, Vector2.ONE * (side / 100.0))
	if texture != null:
		_draw_photo(texture)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	if item_id.is_empty():
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	match item_id:
		"milk":
			_draw_milk()
		"juice":
			_draw_juice()
		"water":
			_draw_water()
		"tea":
			_draw_tea()
		"cake":
			_draw_cake()
		"cookie":
			_draw_cookie()
		"donut":
			_draw_donut()
		"ice_cream":
			_draw_ice_cream()
		"bread":
			_draw_bread()
		"sandwich":
			_draw_sandwich()
		"egg":
			_draw_egg()
		"cheese":
			_draw_cheese()
		_:
			_draw_fallback()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _box(rect: Rect2, color: Color, radius: float = 8.0) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(int(radius))
	draw_style_box(box, rect)

func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 28:
		var angle := TAU * float(index) / 28.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	draw_colored_polygon(points, color)

func _tri(a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([a, b, c]), color)

func _line(from: Vector2, to: Vector2, color: Color, width: float = 3.0) -> void:
	draw_line(from, to, color, width, true)

func _draw_milk() -> void:
	_tri(Vector2(30, 40), Vector2(70, 40), Vector2(50, 16), Color("E8F3FA"))
	_box(Rect2(30, 38, 40, 50), Color("FFFFFF"), 8)
	_box(Rect2(30, 54, 40, 12), Color("B7DDF0"), 2)
	_ellipse(Vector2(50, 78), 12, 6, Color("EFF7FB"))
	draw_polyline(PackedVector2Array([
		Vector2(20, 40), Vector2(20, 90), Vector2(80, 90), Vector2(80, 40)
	]), Color("D5E4EC"), 2.5, true)
	_tri(Vector2(20, 40), Vector2(50, 12), Vector2(50, 40), Color(0, 0, 0, 0))
	draw_polyline(PackedVector2Array([Vector2(20, 40), Vector2(50, 12), Vector2(80, 40)]), Color("D5E4EC"), 2.5, true)

func _draw_juice() -> void:
	_box(Rect2(34, 30, 32, 56), Color("FFB347"), 10)
	_box(Rect2(34, 30, 32, 14), Color("FFD79A"), 10)
	_line(Vector2(60, 34), Vector2(72, 14), Color("F27C8D"), 5.0)
	_ellipse(Vector2(50, 78), 14, 6, Color("FFC978"))
	_line(Vector2(34, 36), Vector2(34, 80), OUTLINE, 2.0)

func _draw_water() -> void:
	_box(Rect2(38, 32, 24, 56), Color("BFE6F5"), 10)
	_box(Rect2(44, 18, 12, 12), Color("8CCBE3"), 4)
	_box(Rect2(38, 52, 24, 16), Color("EAF7FC"), 4)
	_line(Vector2(44, 40), Vector2(44, 72), Color("FFFFFF"), 3.0)

func _draw_tea() -> void:
	_ellipse(Vector2(50, 84), 26, 7, Color("FFFFFF"))
	_box(Rect2(30, 40, 40, 34), Color("FFFFFF"), 8)
	_ellipse(Vector2(50, 44), 17, 5, Color("B0703C"))
	draw_arc(Vector2(72, 55), 9, -PI * 0.5, PI * 0.5, 12, Color("FFFFFF"), 5.0, true)
	_line(Vector2(44, 34), Vector2(42, 26), Color("D9C3B0"), 3.0)
	_line(Vector2(56, 34), Vector2(58, 26), Color("D9C3B0"), 3.0)
	draw_arc(Vector2(50, 58), 20, 0.1, PI - 0.1, 16, OUTLINE, 2.0, true)

func _draw_cake() -> void:
	_tri(Vector2(24, 80), Vector2(76, 80), Vector2(76, 34), Color("F9D9A0"))
	_tri(Vector2(24, 80), Vector2(76, 34), Vector2(58, 30), Color("F7B6C2"))
	_line(Vector2(24, 66), Vector2(68, 50), Color("F27C8D"), 4.0)
	_line(Vector2(24, 78), Vector2(76, 78), OUTLINE, 2.0)
	draw_circle(Vector2(60, 26), 6, Color("E4556B"))

func _draw_cookie() -> void:
	draw_circle(Vector2(50, 52), 28, Color("E0AC6B"))
	for spot in [Vector2(40, 42), Vector2(60, 45), Vector2(46, 60), Vector2(62, 63), Vector2(53, 52)]:
		draw_circle(spot, 4.5, Color("7B4B2A"))
	draw_arc(Vector2(50, 52), 28, 0, TAU, 32, OUTLINE, 2.0, true)

func _draw_donut() -> void:
	draw_circle(Vector2(50, 52), 29, Color("D89A5C"))
	draw_circle(Vector2(50, 52), 29, Color("D89A5C"))
	draw_circle(Vector2(50, 52), 11, Color("FFF1DC"))
	draw_arc(Vector2(50, 52), 29, 0, TAU, 32, OUTLINE, 2.0, true)
	draw_arc(Vector2(50, 52), 11, 0, TAU, 20, OUTLINE, 2.0, true)
	for index in 6:
		var angle := TAU * float(index) / 6.0 + 0.4
		var start := Vector2(50, 52) + Vector2(cos(angle), sin(angle)) * 17.0
		var end := start + Vector2(cos(angle + 1.2), sin(angle + 1.2)) * 6.0
		_line(start, end, Color("FFFFFF") if index % 2 == 0 else Color("8FD3B6"), 3.0)

func _draw_ice_cream() -> void:
	_tri(Vector2(38, 56), Vector2(62, 56), Vector2(50, 90), Color("E3B778"))
	_line(Vector2(41, 62), Vector2(59, 62), Color("C99A5C"), 2.0)
	_line(Vector2(44, 70), Vector2(56, 70), Color("C99A5C"), 2.0)
	draw_circle(Vector2(42, 46), 15, Color("F7B6C2"))
	draw_circle(Vector2(58, 46), 15, Color("FFF1DC"))
	draw_circle(Vector2(50, 32), 14, Color("F7D9A0"))
	draw_circle(Vector2(50, 22), 4, Color("E4556B"))

func _draw_bread() -> void:
	_box(Rect2(24, 40, 52, 40), Color("E3B778"), 18)
	_box(Rect2(30, 44, 40, 14), Color("F0CE9A"), 8)
	_line(Vector2(36, 70), Vector2(46, 70), Color("C99A5C"), 3.0)
	_line(Vector2(52, 70), Vector2(62, 70), Color("C99A5C"), 3.0)
	draw_arc(Vector2(50, 60), 26, PI + 0.2, TAU - 0.2, 20, OUTLINE, 2.0, true)

func _draw_sandwich() -> void:
	_tri(Vector2(22, 82), Vector2(78, 82), Vector2(50, 30), Color("E3B778"))
	_tri(Vector2(30, 72), Vector2(70, 72), Vector2(50, 44), Color("8FD3B6"))
	_tri(Vector2(33, 64), Vector2(67, 64), Vector2(50, 50), Color("F7A072"))
	_tri(Vector2(22, 82), Vector2(78, 82), Vector2(50, 30), Color(0, 0, 0, 0))
	_line(Vector2(22, 82), Vector2(78, 82), OUTLINE, 2.0)

func _draw_egg() -> void:
	draw_circle(Vector2(50, 54), 30, Color("FFFFFF"))
	draw_circle(Vector2(38, 40), 10, Color("FFFFFF"))
	draw_circle(Vector2(64, 44), 9, Color("FFFFFF"))
	draw_circle(Vector2(52, 54), 13, Color("FFC94A"))
	draw_arc(Vector2(50, 54), 30, 0, TAU, 32, Color("E6D8CB"), 2.0, true)

func _draw_cheese() -> void:
	_tri(Vector2(22, 76), Vector2(78, 76), Vector2(50, 34), Color("FFD166"))
	draw_circle(Vector2(46, 62), 5, Color("F0B841"))
	draw_circle(Vector2(58, 68), 4, Color("F0B841"))
	draw_circle(Vector2(52, 52), 3, Color("F0B841"))
	_line(Vector2(22, 76), Vector2(78, 76), OUTLINE, 2.0)

func _draw_fallback() -> void:
	_box(Rect2(22, 22, 56, 56), Color("F7B6C2"), 14)

## 后端配图按比例居中绘制在 100x100 的方框里。
func _draw_photo(picture: Texture2D) -> void:
	var source := picture.get_size()
	if source.x <= 0.0 or source.y <= 0.0:
		return
	var scale_factor := minf(96.0 / source.x, 96.0 / source.y)
	var draw_size := source * scale_factor
	var origin := Vector2(50.0, 50.0) - draw_size * 0.5
	draw_texture_rect(picture, Rect2(origin, draw_size), false)
