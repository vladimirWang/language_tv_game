class_name StarIcon
extends Control
## 代码绘制的五角星，避免依赖字体里的 ★ 字形（电视端字体不一定有）。

var color: Color = UiKit.YELLOW:
	set(value):
		color = value
		queue_redraw()

func _init(size_px: int = 40) -> void:
	custom_minimum_size = Vector2(size_px, size_px)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var center := size * 0.5
	var outer := minf(size.x, size.y) * 0.5
	var inner := outer * 0.46
	var points := PackedVector2Array()
	for index in 10:
		var radius := outer if index % 2 == 0 else inner
		var angle := -PI * 0.5 + float(index) * PI / 5.0
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, color)
