class_name MicIcon
extends Control
## 话筒遮罩：轮到孩子开口时盖在最上层，用真实音量画扩散声波与电平条，让孩子知道系统听见了。

## 满格音量对应的峰值振幅（超过就按满格画）。
const LEVEL_FULL := 0.12
## 波动平滑系数：越大越跟手，越小越平滑。
const LEVEL_SMOOTH := 18.0

var _time := 0.0
var _level := 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func _process(delta: float) -> void:
	if not visible:
		_level = 0.0
		return
	_time += delta
	var target := 0.0
	if Mic.recording:
		target = clampf(Mic.last_peak / LEVEL_FULL, 0.0, 1.0)
	_level = lerpf(_level, target, clampf(delta * LEVEL_SMOOTH, 0.0, 1.0))
	queue_redraw()

func _draw() -> void:
	# 遮罩底板：半透明白色面板，压在柜台与顾客之上，突出「轮到你说话」
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(1.0, 1.0, 1.0, 0.88)
	panel.set_corner_radius_all(int(minf(size.x, size.y) * 0.16))
	panel.border_color = Color(UiKit.COFFEE.r, UiKit.COFFEE.g, UiKit.COFFEE.b, 0.32)
	panel.set_border_width_all(3)
	draw_style_box(panel, Rect2(Vector2.ZERO, size))

	# 以下全部按面板短边等比缩放，换分辨率也不会走形
	var unit := minf(size.x, size.y)
	var base := unit * 0.25
	var center := Vector2(size.x * 0.5, size.y * 0.44)
	var breath := 0.5 + 0.5 * sin(_time * 3.0)

	# 声波圈：说话时向外扩散，越大声圈越大越亮
	for index in 3:
		var phase := fmod(_time * 1.5 + index * 0.33, 1.0)
		var radius := base * 1.08 + phase * base * (0.22 + _level * 0.42)
		var alpha := (1.0 - phase) * (0.12 + _level * 0.55)
		draw_arc(center, radius, 0.0, TAU, 64,
			Color(UiKit.COFFEE.r, UiKit.COFFEE.g, UiKit.COFFEE.b, alpha), maxf(2.0, unit * 0.014), true)

	# 底盘：安静时轻微呼吸，有声音时随音量放大
	draw_circle(center, base * (0.94 + _level * 0.12), Color(1.0, 1.0, 1.0, 0.96))
	draw_arc(center, base, 0.0, TAU, 64,
		Color(UiKit.COFFEE.r, UiKit.COFFEE.g, UiKit.COFFEE.b, 0.55 + breath * 0.45), maxf(2.0, unit * 0.016), true)

	# 话筒头
	var capsule := StyleBoxFlat.new()
	capsule.bg_color = UiKit.COFFEE
	capsule.set_corner_radius_all(int(base * 0.34))
	draw_style_box(capsule, Rect2(
		center.x - base * 0.31, center.y - base * 0.72, base * 0.62, base * 0.96))

	# 支架与底座
	draw_arc(Vector2(center.x, center.y - base * 0.06), base * 0.5, 0.15, PI - 0.15, 28,
		UiKit.COFFEE, maxf(2.0, unit * 0.016), true)
	draw_line(Vector2(center.x, center.y + base * 0.44), Vector2(center.x, center.y + base * 0.66),
		UiKit.COFFEE, maxf(2.0, unit * 0.016))
	draw_line(Vector2(center.x - base * 0.27, center.y + base * 0.66), Vector2(center.x + base * 0.27, center.y + base * 0.66),
		UiKit.COFFEE, maxf(2.0, unit * 0.016))

	# 底部电平条：录到声音才点亮，越长越亮说明音量越大
	var bar_width := unit * 0.045
	var bar_gap := unit * 0.03
	var bars_left := size.x * 0.5 - (bar_width * 5.0 + bar_gap * 4.0) * 0.5
	var baseline := size.y - unit * 0.10
	for index in 5:
		var lit := clampf(_level * 5.0 - index, 0.0, 1.0)
		var bar_height := unit * (0.03 + lit * 0.14)
		var x := bars_left + index * (bar_width + bar_gap)
		var color := Color(UiKit.COFFEE.r, UiKit.COFFEE.g, UiKit.COFFEE.b, 0.22 + lit * 0.78)
		draw_rect(Rect2(x, baseline - bar_height, bar_width, bar_height), color, true)
