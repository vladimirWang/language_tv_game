extends ScreenBase
## 标题页：开始营业 / 家长入口。

const BUTTON_SIZE := Vector2(460, 82)

var _buttons: Array = []
var _focus := 0
var _time := 0.0

func _ready() -> void:
	_build()
	Audio.play_voice("fb_welcome")

func _build() -> void:
	var title := UiKit.label("Dongdong Cafe", 78, UiKit.COFFEE)
	title.position = Vector2(0, 118)
	title.size = Vector2(1280, 100)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.outlined(title, 10, Color("FFF8EC"))
	add_child(title)

	var subtitle := UiKit.label("A little cafe to learn English", 30, UiKit.DARK)
	subtitle.position = Vector2(0, 220)
	subtitle.size = Vector2(1280, 44)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(subtitle)

	var icons := HBoxContainer.new()
	icons.add_theme_constant_override("separation", 26)
	icons.position = Vector2(0, 286)
	icons.size = Vector2(1280, 96)
	icons.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(icons)
	for id in ["milk", "cake", "cookie", "juice", "egg"]:
		var icon := ItemIcon.new(id, 88)
		icon.custom_minimum_size = Vector2(88, 88)
		icons.add_child(icon)

	_buttons.append(_add_button("Start Shop", Vector2(410, 384)))
	_buttons.append(_add_button("Parent", Vector2(410, 486)))
	_refresh_focus()

	var stats := UiKit.label(_stats_text(), 26, UiKit.COFFEE)
	stats.position = Vector2(0, 604)
	stats.size = Vector2(1280, 34)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.outlined(stats, 8, Color("FFF8EC"))
	add_child(stats)

	var hint := UiKit.label("D-pad: choose        OK: confirm        Back: leave", 24, Color("FFF3E0"))
	hint.position = Vector2(0, 652)
	hint.size = Vector2(1280, 30)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)

	var star := StarIcon.new(38)
	star.position = Vector2(36, 30)
	add_child(star)
	var star_label := UiKit.label(str(SaveData.stars), 34, UiKit.COFFEE)
	star_label.position = Vector2(80, 26)
	star_label.size = Vector2(200, 48)
	add_child(star_label)

func _add_button(button_text: String, pos: Vector2) -> FocusButton:
	var button := FocusButton.new(button_text, BUTTON_SIZE)
	button.position = pos
	add_child(button)
	return button

func _stats_text() -> String:
	if SaveData.orders_completed <= 0:
		return "Ready to open the cafe!"
	return "Stars %d     Orders served %d" % [SaveData.stars, SaveData.orders_completed]

func _refresh_focus() -> void:
	for index in _buttons.size():
		_buttons[index].focused = index == _focus

func handle_action(action: String) -> void:
	if action == "up" or action == "down":
		_focus = 1 - _focus
		_refresh_focus()
		Audio.play_sfx("sfx_click")
	elif action == "confirm":
		Audio.play_sfx("sfx_click")
		if _focus == 0:
			GameFlow.goto("shop")
		else:
			GameFlow.goto("parent")

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("FFE9C7"))
	for index in range(0, 1280, 96):
		var x := float(index) + fmod(_time * 8.0, 96.0)
		draw_rect(Rect2(x, 0, 48, 720), Color(1, 0.96, 0.88, 0.55))
	# 底部吧台与冒热气的杯子
	draw_rect(Rect2(0, 600, 1280, 120), Color("D9A066"))
	draw_rect(Rect2(0, 592, 1280, 14), Color("B87B4F"))
	var cup_x := 1110.0
	draw_style_box(UiKit.flat(Color("FFFFFF"), 16), Rect2(cup_x, 640, 96, 74))
	draw_style_box(UiKit.flat(Color("F2A65A"), 10), Rect2(cup_x + 10, 652, 76, 14))
	draw_arc(Vector2(cup_x + 106, 676), 20, -PI * 0.5, PI * 0.5, 14, Color("FFFFFF"), 9.0, true)
	for index in 2:
		var phase := fmod(_time * 0.8 + index * 0.5, 1.0)
		var steam_y := 628.0 - phase * 26.0
		draw_circle(Vector2(cup_x + 34 + index * 28, steam_y), 6.0 * (1.0 - phase * 0.5), Color(1, 1, 1, 0.7 * (1.0 - phase)))
