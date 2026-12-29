class_name UiKit
extends RefCounted
## 界面公共样式：配色、字体大小、圆角面板。所有界面共用一套，保证电视上远看清爽。

const CREAM := Color("FFF1DC")
const PAPER := Color("FFFBF2")
const COFFEE := Color("A9714B")
const WOOD := Color("C98B5E")
const DARK := Color("3E2C24")
const MINT := Color("8FD3B6")
const PEACH := Color("F7A072")
const YELLOW := Color("FFC94A")
const SKY := Color("9AD2E8")
const WHITE := Color("FFFFFF")
const PINK := Color("F7B6C2")

static func flat(bg: Color, radius: int = 20, border_color: Color = Color(0, 0, 0, 0), border_width: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	if border_width > 0:
		box.border_color = border_color
		box.set_border_width_all(border_width)
	return box

static func label(text: String, size_px: int, color: Color = DARK) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", size_px)
	node.add_theme_color_override("font_color", color)
	return node

static func outlined(node: Label, width: int = 8, color: Color = WHITE) -> void:
	node.add_theme_constant_override("outline_size", width)
	node.add_theme_color_override("font_outline_color", color)

## Godot 默认字体没有中文字形，后台填的中文标题会变方块，这里退回英文编码显示。
static func ascii_or(text: String, fallback: String) -> String:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return fallback
	for index in trimmed.length():
		if trimmed.unicode_at(index) > 127:
			return fallback
	return trimmed

static func panel(bg: Color, radius: int = 24, border_color: Color = Color(0, 0, 0, 0), border_width: int = 0) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", flat(bg, radius, border_color, border_width))
	return node

static func fill(node: Control) -> void:
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
