class_name ShelfSlot
extends Control
## 货架格子：商品图标 + 单词。focused 表示当前遥控器焦点，hint 表示“再试一次”后的引导高亮。

var item: Dictionary = {}
var focused := false:
	set(value):
		focused = value
		queue_redraw()
		_update_anim()
var hint := false:
	set(value):
		hint = value
		queue_redraw()

var _icon: ItemIcon
var _label: Label
var _time := 0.0

func _init(item_data: Dictionary, slot_size: Vector2 = Vector2(150, 138)) -> void:
	item = item_data
	custom_minimum_size = slot_size
	size = slot_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_size := 92
	_icon = ItemIcon.new(str(item.get("id", "")), icon_size)
	_icon.position = Vector2((slot_size.x - icon_size) * 0.5, 8)
	_icon.size = Vector2(icon_size, icon_size)
	add_child(_icon)
	_label = UiKit.label(str(item.get("word", "")), 22, UiKit.DARK)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(0, slot_size.y - 34)
	_label.size = Vector2(slot_size.x, 30)
	add_child(_label)

func _process(delta: float) -> void:
	if hint:
		_time += delta
		queue_redraw()

## 后端商品配图异步加载；失败就保留本地矢量图标。
func _ready() -> void:
	var url := str(item.get("image_url", ""))
	if url.is_empty():
		return
	var picture: Texture2D = await Media.image(url)
	if picture == null or not is_instance_valid(_icon) or not is_inside_tree():
		return
	_icon.texture = picture

func _update_anim() -> void:
	if not is_inside_tree():
		return
	var target := Vector2(1.06, 1.06) if focused else Vector2.ONE
	var tween := create_tween()
	tween.tween_property(self, "scale", target, 0.1)

func _draw() -> void:
	var border := Color("EBD7BE")
	var width := 2
	var bg := Color("FFF9EE")
	if hint:
		border = Color("8FD3B6")
		width = 6
	if focused:
		border = UiKit.YELLOW
		width = 7
		bg = Color("FFF2CF")
	draw_style_box(UiKit.flat(bg, 20, border, width), Rect2(Vector2.ZERO, size))
	if hint and not focused:
		var alpha := 0.35 + 0.3 * absf(sin(_time * 3.0))
		draw_style_box(UiKit.flat(Color(0.55, 0.85, 0.72, alpha), 20, Color("8FD3B6"), 5), Rect2(Vector2.ZERO, size))
