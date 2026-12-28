extends Node
## 输入抽象层：遥控器 / 手柄 / 键盘 / 网关事件统一成游戏动作，界面只认动作名。
## 方向键支持“按住连发”，冷却时间对 4 岁孩子的手感做了放宽。

signal action_pressed(action: String)

const DIRECTIONAL := ["left", "right", "up", "down"]
const FIRST_DELAY := 0.38
const REPEAT_INTERVAL := 0.15

var last_action := ""
var last_action_at := 0.0
var _hold: Dictionary = {}
var _repeat_acc: Dictionary = {}
var _enabled := true

func _ready() -> void:
	_ensure_action("voice", [KEY_V], [JOY_BUTTON_Y])
	_ensure_action("debug_parent", [KEY_P], [])

func set_enabled(value: bool) -> void:
	_enabled = value

func _ensure_action(action: String, keys: Array, joy_buttons: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)
	for key in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = key
		InputMap.action_add_event(action, key_event)
	for button in joy_buttons:
		var pad_event := InputEventJoypadButton.new()
		pad_event.button_index = button
		InputMap.action_add_event(action, pad_event)

func _process(delta: float) -> void:
	if not _enabled:
		return
	for dir in DIRECTIONAL:
		var action := "ui_" + String(dir)
		if not Input.is_action_pressed(action):
			_hold.erase(dir)
			_repeat_acc.erase(dir)
			continue
		if not _hold.has(dir):
			# 某些设备（如只发摇杆轴的手柄）不会走按键事件，这里兜底补发一次
			_hold[dir] = 0.0
			_emit(String(dir))
			continue
		var held: float = float(_hold[dir]) + delta
		_hold[dir] = held
		if held < FIRST_DELAY:
			continue
		var acc: float = float(_repeat_acc.get(dir, REPEAT_INTERVAL)) + delta
		if acc >= REPEAT_INTERVAL:
			acc = 0.0
			_emit(String(dir))
		_repeat_acc[dir] = acc

func _input(event: InputEvent) -> void:
	if not _enabled:
		return
	# 方向键用事件触发，避免极短按压（遥控器短 scancode、自动化注入）被逐帧轮询漏掉
	for dir in DIRECTIONAL:
		if event.is_action_pressed("ui_" + String(dir), false):
			_hold[dir] = 0.0
			_repeat_acc.erase(dir)
			_emit(String(dir))
			return
	if event.is_action_pressed("ui_accept", false):
		_emit("confirm")
	elif event.is_action_pressed("ui_cancel", false):
		_emit("cancel")
	elif event.is_action_pressed("voice", false):
		_emit("voice")
	elif event.is_action_pressed("debug_parent", false):
		_emit("parent")

func _notification(what: int) -> void:
	# Android 电视遥控器的返回键不会变成 Escape，而是系统返回请求，这里统一成 cancel。
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_emit("cancel")

func _emit(action: String) -> void:
	last_action = action
	last_action_at = Time.get_ticks_msec() / 1000.0
	action_pressed.emit(action)
