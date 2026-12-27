extends Node
## 语音识别可选层：默认关闭。开启后连接树莓派 / 手机网关（WebSocket）接收识别文本。
## 网关协议：发送 {"type":"speech","text":"apple"}。识别不可用时游戏不感知，方向键照常兜底。

signal speech_result(text: String)
signal status_changed(status: String)

var _socket := WebSocketPeer.new()
var _active := false
var _status := "off"

func _ready() -> void:
	apply_settings()

func apply_settings() -> void:
	var want := bool(SaveData.settings.get("speech", false))
	var url := str(SaveData.settings.get("gateway_url", "")).strip_edges()
	if not want or url.is_empty():
		disconnect_gateway()
		return
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		return
	connect_gateway(url)

func connect_gateway(url: String) -> void:
	_socket = WebSocketPeer.new()
	var err := _socket.connect_to_url(url)
	if err != OK:
		_set_status("error")
		return
	_active = true
	_set_status("connecting")

func disconnect_gateway() -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_socket.close()
	_active = false
	_set_status("off")

func _process(_delta: float) -> void:
	if not _active:
		return
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if _status != "online":
			_set_status("online")
		while _socket.get_available_packet_count() > 0:
			_handle_packet(_socket.get_packet().get_string_from_utf8())
	elif state == WebSocketPeer.STATE_CLOSED:
		_active = false
		_set_status("offline")

func _handle_packet(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	if str(data.get("type", "")) != "speech":
		return
	var text := str(data.get("text", "")).strip_edges()
	if not text.is_empty():
		speech_result.emit(text)

func status() -> String:
	return _status

func is_online() -> bool:
	return _status == "online"

func normalize(text: String) -> String:
	var lowered := text.to_lower()
	var kept := ""
	for index in lowered.length():
		var code := lowered.unicode_at(index)
		var is_letter := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		kept += String.chr(code) if is_letter else " "
	var parts := kept.split(" ", false)
	return " ".join(parts)

func matches(spoken: String, accepted: Array) -> bool:
	var normalized := normalize(spoken)
	if normalized.is_empty():
		return false
	var padded := " " + normalized + " "
	for target in accepted:
		var word := normalize(str(target))
		if word.is_empty():
			continue
		if normalized == word or padded.contains(" " + word + " "):
			return true
	return false

func _set_status(value: String) -> void:
	if _status == value:
		return
	_status = value
	status_changed.emit(value)
