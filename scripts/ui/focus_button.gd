class_name FocusButton
extends Control
## 大号焦点按钮：遥控器上下切换，支持右侧显示当前值（On / Off / 5 orders）。

var focused := false:
	set(value):
		focused = value
		queue_redraw()
		_pulse()
var text := "":
	set(value):
		text = value
		if _title != null:
			_title.text = value

var _title: Label
var _value: Label
var _value_text := ""

func _init(label_text: String = "", min_size: Vector2 = Vector2(460, 78)) -> void:
	text = label_text
	custom_minimum_size = min_size
	size = min_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = UiKit.label(label_text, 34, UiKit.DARK)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_title)
	UiKit.fill(_title)
	_value = UiKit.label("", 30, UiKit.COFFEE)
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_value.anchor_left = 0.42
	_value.anchor_right = 1.0
	_value.anchor_bottom = 1.0
	_value.offset_right = -46.0
	add_child(_value)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		pivot_offset = size * 0.5
		queue_redraw()

func set_value_text(value: String) -> void:
	_value_text = value
	if _value != null:
		_value.text = value

func _pulse() -> void:
	if not is_inside_tree():
		return
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2(1.04, 1.04) if focused else Vector2.ONE, 0.12)

func _draw() -> void:
	var filled := focused
	var bg := Color("FFE7B8") if filled else Color("FFFBF2")
	var border := UiKit.YELLOW if filled else Color("E4CBB0")
	draw_style_box(UiKit.flat(bg, 22, border, 6 if filled else 2), Rect2(Vector2.ZERO, size))
	if filled:
		draw_circle(Vector2(30, size.y * 0.5), 7, UiKit.PEACH)
		draw_circle(Vector2(size.x - 30, size.y * 0.5), 7, UiKit.PEACH)
