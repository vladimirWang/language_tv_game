extends ScreenBase
## 家长入口：先过一道口算门（4 岁孩子答不出来），再进设置。
## 可关闭语音、语音识别、体感入口，调整每日订单数，重置进度，做遥控器按键测试。

const ROW_WIDTH := 660.0
const ROW_HEIGHT := 58.0
const ROW_TOP := 176.0
const ROW_GAP := 62.0

var _state := "gate"
var _focus := 0

var _gate_buttons: Array = []
var _gate_question := ""
var _gate_answer := 0
var _gate_row: HBoxContainer

var _rows: Array = []
var _footer: Label
var _progress_label: Label
var _progress_text := ""
var _toast: Label
var _test_panel: Control
var _test_label: Label
var _reset_armed := false
var _last_event_text := ""

func _ready() -> void:
	_build_gate()
	InputRouter.action_pressed.connect(_on_any_action)

func _build_gate() -> void:
	var bg := ColorRect.new()
	bg.color = Color("FFF4E2")
	UiKit.fill(bg)
	add_child(bg)

	var title := UiKit.label("For grown-ups", 56, UiKit.COFFEE)
	title.position = Vector2(0, 90)
	title.size = Vector2(1280, 70)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var left := randi_range(1, 4)
	var right := randi_range(1, 4)
	_gate_answer = left + right
	_gate_question = "%d + %d = ?" % [left, right]
	var question := UiKit.label(_gate_question, 72, UiKit.DARK)
	question.position = Vector2(0, 230)
	question.size = Vector2(1280, 90)
	question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(question)

	var options := [_gate_answer, _gate_answer + 1, maxi(1, _gate_answer - 2)]
	options.shuffle()
	_gate_row = HBoxContainer.new()
	_gate_row.add_theme_constant_override("separation", 30)
	_gate_row.position = Vector2(0, 386)
	_gate_row.size = Vector2(1280, 110)
	_gate_row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_gate_row)
	for index in options.size():
		var button := FocusButton.new(str(options[index]), Vector2(180, 100))
		button.custom_minimum_size = Vector2(180, 100)
		_gate_row.add_child(button)
		_gate_buttons.append(button)
		if int(options[index]) == _gate_answer:
			_gate_buttons[index].set_meta("answer", true)
	_refresh_gate()

	var hint := UiKit.label("This area is for parents. Back: leave", 26, Color("8C6A55"))
	hint.position = Vector2(0, 620)
	hint.size = Vector2(1280, 40)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)

func _refresh_gate() -> void:
	for index in _gate_buttons.size():
		_gate_buttons[index].focused = index == _focus

func _build_menu() -> void:
	for child in get_children():
		child.queue_free()
	_rows.clear()
	_gate_buttons.clear()

	var bg := ColorRect.new()
	bg.color = Color("FFF4E2")
	UiKit.fill(bg)
	add_child(bg)

	var title := UiKit.label("Parent Settings", 44, UiKit.COFFEE)
	title.position = Vector2(0, 40)
	title.size = Vector2(1280, 60)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	for index in 7:
		var row := FocusButton.new("", Vector2(ROW_WIDTH, ROW_HEIGHT))
		row.position = Vector2((1280 - ROW_WIDTH) * 0.5, ROW_TOP + index * ROW_GAP)
		add_child(row)
		_rows.append(row)

	_footer = UiKit.label("", 20, Color("8C6A55"))
	_footer.position = Vector2(0, 606)
	_footer.size = Vector2(1280, 28)
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_footer)

	# 后端进度：当前主题第几天、待复习多少（只读，取不到也不影响设置）。
	_progress_label = UiKit.label(_progress_text, 20, Color("3F9A6E"))
	_progress_label.position = Vector2(0, 634)
	_progress_label.size = Vector2(1280, 28)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_progress_label)

	_toast = UiKit.label("", 26, Color("3F9A6E"))
	_toast.position = Vector2(0, 110)
	_toast.size = Vector2(1280, 34)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)

	var hint := UiKit.label("Up / Down: move     Left / Right: change     OK: select     Back: leave", 20, Color("8C6A55"))
	hint.position = Vector2(0, 668)
	hint.size = Vector2(1280, 26)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)

	_state = "menu"
	_focus = 0
	_reset_armed = false
	_refresh_rows()
	_load_progress()

func _row_labels() -> Array:
	var voice_on := bool(SaveData.settings.get("voice", true))
	var speech_on := bool(SaveData.settings.get("speech", false))
	var motion_on := bool(SaveData.settings.get("motion", false))
	var orders := SaveData.effective_orders_per_day()
	return [
		{"text": "Spoken voice", "value": "On" if voice_on else "Off", "editable": true},
		{"text": "Speech recognition", "value": Speech.status_text() if speech_on else "Off", "editable": true},
		{"text": "Motion (Joy-Con)", "value": "On (no device)" if motion_on else "Off", "editable": true},
		{"text": "Orders per day", "value": str(orders), "editable": true},
		{"text": "Reset progress", "value": "Press OK twice" if _reset_armed else "", "editable": false},
		{"text": "Remote input test", "value": _last_event_text, "editable": false},
		{"text": "Back to title", "value": "", "editable": false},
	]

func _refresh_rows() -> void:
	var labels := _row_labels()
	for index in _rows.size():
		var row: FocusButton = _rows[index]
		var data: Dictionary = labels[index]
		row.text = str(data["text"])
		row.set_value_text(str(data["value"]))
		row.focused = index == _focus
	var words := SaveData.word_stats.size()
	_footer.text = "Words seen %d     Correct %d     Wrong %d     Stars %d" % [
		words, SaveData.total_correct, SaveData.total_wrong, SaveData.stars
	]

## 后端进度只读展示；后端不可用时给出本地提示，不阻塞设置操作。
func _load_progress() -> void:
	if not Backend.enabled():
		_progress_text = "Lesson: built-in menu (server not configured)"
		_refresh_progress()
		return
	_progress_text = "Lesson: loading..."
	_refresh_progress()
	var data: Dictionary = await Backend.load_progress()
	if not is_inside_tree():
		return
	if data.is_empty():
		_progress_text = "Lesson: server unavailable"
		_refresh_progress()
		return
	# 主题标题可能是中文，Godot 默认字体显示不了，退回显示英文编码。
	var title := UiKit.ascii_or(str(data.get("theme_title", "")), str(data.get("theme_code", "")).strip_edges())
	if title.is_empty():
		title = "theme"
	_progress_text = "Lesson: %s · day %d/%d · review %d words, %d phrases" % [
		title,
		int(data.get("theme_day", 1)),
		int(data.get("theme_day_end", 1)),
		int(data.get("due_words", 0)),
		int(data.get("due_templates", 0)),
	]
	_refresh_progress()

func _refresh_progress() -> void:
	if _progress_label != null and is_instance_valid(_progress_label):
		_progress_label.text = _progress_text

func _change_value(direction: int) -> void:
	if _focus == 0:
		var voice_on := bool(SaveData.settings.get("voice", true))
		SaveData.set_setting("voice", not voice_on)
	elif _focus == 1:
		var speech_on := bool(SaveData.settings.get("speech", false))
		SaveData.set_setting("speech", not speech_on)
		Speech.apply_settings()
		_toast_message("Speech off" if speech_on else "Searching speech gateway...")
	elif _focus == 2:
		var motion_on := bool(SaveData.settings.get("motion", false))
		SaveData.set_setting("motion", not motion_on)
		_toast_message("Motion is not implemented yet")
	elif _focus == 3:
		var current := SaveData.effective_orders_per_day()
		var options := [3, 5, 7]
		var pos := options.find(current)
		pos = (pos + direction + options.size()) % options.size()
		SaveData.set_setting("orders_per_day", options[pos])
	_refresh_rows()

func _activate_row() -> void:
	match _focus:
		0, 1, 2:
			_change_value(1)
		3:
			_change_value(1)
		4:
			if _reset_armed:
				SaveData.reset_progress()
				_reset_armed = false
				_toast_message("Progress cleared")
				Audio.play_sfx("sfx_unlock")
			else:
				_reset_armed = true
			_refresh_rows()
		5:
			_open_test()
		6:
			GameFlow.goto("title")

func _open_test() -> void:
	_state = "test"
	_test_panel = Control.new()
	UiKit.fill(_test_panel)
	add_child(_test_panel)
	var dim := ColorRect.new()
	dim.color = Color(0.24, 0.16, 0.12, 0.55)
	UiKit.fill(dim)
	_test_panel.add_child(dim)
	var panel := UiKit.panel(UiKit.PAPER, 28, UiKit.YELLOW, 8)
	panel.position = Vector2(240, 150)
	panel.size = Vector2(800, 420)
	_test_panel.add_child(panel)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 18)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	panel.add_child(margin)
	margin.add_child(column)
	var title := UiKit.label("Remote input test", 40, UiKit.COFFEE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	_test_label = UiKit.label("Press any button on the remote", 32, UiKit.DARK)
	_test_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_test_label.custom_minimum_size = Vector2(700, 120)
	_test_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_test_label)
	var hint := UiKit.label("OK or Back to close", 24, Color("8C6A55"))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)

func _close_test() -> void:
	if _test_panel != null:
		_test_panel.queue_free()
		_test_panel = null
	_state = "menu"
	_refresh_rows()

func _on_any_action(action: String) -> void:
	if _state != "test" or _test_label == null:
		return
	if action == "confirm" or action == "cancel":
		_close_test()
		return
	_test_label.text = "Last action:\n%s" % action

func _toast_message(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_interval(1.6)
	tween.tween_property(_toast, "modulate:a", 0.0, 0.4)

func handle_action(action: String) -> void:
	if _state == "gate":
		if action == "left" or action == "right":
			_focus = (_focus + (1 if action == "right" else -1) + _gate_buttons.size()) % _gate_buttons.size()
			_refresh_gate()
			Audio.play_sfx("sfx_click")
		elif action == "confirm":
			if _gate_buttons[_focus].has_meta("answer"):
				Audio.play_sfx("sfx_correct")
				_build_menu()
			else:
				Audio.play_sfx("sfx_wrong")
				GameFlow.goto("title")
		elif action == "cancel":
			GameFlow.goto("title")
		return

	if _state == "test":
		return

	if action == "up":
		_focus = (_focus - 1 + _rows.size()) % _rows.size()
		_reset_armed = false
		_refresh_rows()
		Audio.play_sfx("sfx_click")
	elif action == "down":
		_focus = (_focus + 1) % _rows.size()
		_reset_armed = false
		_refresh_rows()
		Audio.play_sfx("sfx_click")
	elif action == "left":
		_change_value(-1)
		Audio.play_sfx("sfx_click")
	elif action == "right":
		_change_value(1)
		Audio.play_sfx("sfx_click")
	elif action == "confirm":
		Audio.play_sfx("sfx_click")
		_activate_row()
	elif action == "cancel":
		Audio.play_sfx("sfx_click")
		GameFlow.goto("title")
