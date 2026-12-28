extends Node
## Joy-Con 网关客户端：树莓派解析 0x30 报告后以 JSON 推上来，这里翻译成游戏动作。
## 协议见 gateway/joycon_bridge.py；界面只认动作名，不感知手柄的存在。

const STICK_THRESHOLD := 0.5      # 摇杆推到多少算一次方向
const STICK_RELEASE := 0.3        # 回中阈值，防止抖动重复触发
const REPEAT_INTERVAL := 0.30     # 摇杆持续推住时的连发间隔
const PRESS_HOLD := 0.12          # 模拟按键按住的时长
const TILT_THRESHOLD := 16.0      # 倾斜多少度算一次方向（度）
const TILT_COOLDOWN := 0.55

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

	var stick: Dictionary = data.get("stick", {})
	_drive_stick(float(stick.get("x", 0.0)), float(stick.get("y", 0.0)))

	if _motion_enabled():
		var tilt: Dictionary = data.get("tilt", {})
		_drive_tilt(float(tilt.get("roll", 0.0)))

func _drive_stick(x: float, y: float) -> void:
	var dir := ""
	if absf(x) >= STICK_THRESHOLD and absf(x) >= absf(y):
		dir = "right" if x > 0.0 else "left"
	elif absf(y) >= STICK_THRESHOLD:
		dir = "down" if y > 0.0 else "up"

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

func _drive_tilt(roll: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _tilt_at or absf(roll) < TILT_THRESHOLD:
		return
	_tilt_at = now + TILT_COOLDOWN
	_fire("ui_left" if roll > 0.0 else "ui_right")

func _motion_enabled() -> bool:
	var settings = SaveData.get("settings")
	return settings is Dictionary and bool(settings.get("motion", false))

# ---------- 动作注入 ----------
func _fire(action: String) -> void:
	print("[JOYCON] 动作 ", action)
	Input.action_press(action)
	_releases.append({"action": action, "at": Time.get_ticks_msec() / 1000.0 + PRESS_HOLD})

func _flush_releases() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _releases.is_empty() and float(_releases[0]["at"]) <= now:
		Input.action_release(String(_releases[0]["action"]))
		_releases.remove_at(0)
