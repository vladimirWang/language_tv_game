extends Node
## Joy-Con 网关客户端：树莓派解析 0x30 报告后以 JSON 推上来，这里翻译成游戏动作。
## 协议见 gateway/joycon_bridge.py；界面只认动作名，不感知手柄的存在。

const ENABLE_STICK := true        # 摇杆导航（网关已按 12 位打包解码，静止不漂）
const ENABLE_TILT := false        # 倾斜导航作为备选，默认关闭
const STICK_THRESHOLD := 0.6      # 摇杆推到多少算一次方向
const STICK_RELEASE := 0.35       # 回中阈值（迟滞），需回中才允许下一次触发
const REPEAT_INTERVAL := 0.30     # 摇杆持续推住时的连发间隔
const PRESS_HOLD := 0.12          # 模拟按键按住的时长
const TILT_THRESHOLD := 12.0      # 倾斜多少度算一次方向（度）；静止时约 0.5°，不会误触
const TILT_COOLDOWN := 0.45

const BUTTON_ACTIONS := {
	"A": "ui_accept",
	"PLUS": "ui_accept",
	"B": "ui_cancel",
	"MINUS": "ui_cancel",
}

var _ws := WebSocketPeer.new()
var _url := ""
var _status := "off"
var _connected := false
var _prev_buttons: Array = []
var _dir := ""
var _repeat_at := 0.0
var _tilt_at := 0.0
var _releases: Array = []

func _ready() -> void:
	call_deferred("_start")

func status_text() -> String:
	return _status

func _start() -> void:
	_url = SaveData.effective_joycon_url()
	if _url == "":
		print("[JOYCON] 未配置 joycon_url，手柄通道关闭")
		return
	print("[JOYCON] 连接网关 ", _url)
	_ws.connect_to_url(_url)
	_status = "connecting"

func _process(_delta: float) -> void:
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _connected:
				_connected = true
				_status = "online"
				print("[JOYCON] 已连接网关")
			while _ws.get_available_packet_count() > 0:
				_handle(_ws.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			if _connected:
				_connected = false
				_status = "offline"
				print("[JOYCON] 网关断开")
	_flush_releases()

# ---------- 报文 ----------
func _handle(text: String) -> void:
	var data = JSON.parse_string(text)
	if data is not Dictionary:
		return
	var buttons: Array = data.get("buttons", [])
	if bool(data.get("connected", false)):
		for name in buttons:
			if not _prev_buttons.has(name) and BUTTON_ACTIONS.has(name):
				_fire(str(BUTTON_ACTIONS[name]))
	_prev_buttons = buttons.duplicate()

	if ENABLE_STICK:
		var stick: Dictionary = data.get("stick", {})
		_drive_stick(float(stick.get("x", 0.0)), float(stick.get("y", 0.0)))

	if ENABLE_TILT:
		var tilt: Dictionary = data.get("tilt", {})
		_drive_tilt(float(tilt.get("roll", 0.0)), float(tilt.get("pitch", 0.0)))

func _drive_stick(x: float, y: float) -> void:
	var dir := ""
	if absf(x) >= STICK_THRESHOLD and absf(x) >= absf(y):
		dir = "right" if x > 0.0 else "left"
	elif absf(y) >= STICK_THRESHOLD:
		dir = "up" if y > 0.0 else "down"

	var now := Time.get_ticks_msec() / 1000.0
	if dir == "":
		if absf(x) < STICK_RELEASE and absf(y) < STICK_RELEASE:
			_dir = ""
		return
	if dir != _dir:
		_dir = dir
		_repeat_at = now + REPEAT_INTERVAL
		_fire("ui_" + dir)
	elif now >= _repeat_at:
		_repeat_at = now + REPEAT_INTERVAL
		_fire("ui_" + dir)

## 倾斜手柄切栏：左右用横滚(roll)，上下用俯仰(pitch)；两者都超过阈值时以幅度大的为准。
func _drive_tilt(roll: float, pitch: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _tilt_at:
		return
	var dir := ""
	if absf(roll) >= TILT_THRESHOLD and absf(roll) >= absf(pitch):
		dir = "left" if roll > 0.0 else "right"
	elif absf(pitch) >= TILT_THRESHOLD:
		dir = "up" if pitch > 0.0 else "down"
	if dir == "":
		return
	_tilt_at = now + TILT_COOLDOWN
	_fire("ui_" + dir)

# ---------- 动作注入 ----------
func _fire(action: String) -> void:
	print("[JOYCON] 动作 ", action)
	_send_action(action, true)
	_releases.append({"action": action, "at": Time.get_ticks_msec() / 1000.0 + PRESS_HOLD})

func _flush_releases() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _releases.is_empty() and float(_releases[0]["at"]) <= now:
		_send_action(String(_releases[0]["action"]), false)
		_releases.remove_at(0)

## 必须走 parse_input_event：Input.action_press 只改轮询状态，不会触发 _input，
## 而确认/返回是事件型动作（InputRouter 在 _input 里处理）。
func _send_action(action: String, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
