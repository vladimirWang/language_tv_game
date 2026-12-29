extends Node
## 语音识别可选层：默认关闭。开启后先 UDP 局域网发现网关（树莓派/手机），再连 WebSocket 收识别文本。
## 网关协议见 gateway/speech_gateway.py；
## 识别不可用时游戏不感知，遥控器始终是主输入。

signal speech_result(text: String)
signal status_changed(status: String)

const DISCOVER_PORT := 8766
const DISCOVER_REQUEST := "DONGDONG_CAFE_DISCOVER"
const DISCOVER_REPLY := "DONGDONG_CAFE_GATEWAY"
const DISCOVER_INTERVAL := 1.5
const DISCOVER_ATTEMPTS := 40
## 连上 WebSocket 的超时：网关没启动时避免一直停在 Connecting...
const CONNECT_TIMEOUT := 6.0
## 未连上时重试间隔（秒）。
const RETRY_INTERVAL := 15.0

var _socket := WebSocketPeer.new()
var _udp := PacketPeerUDP.new()
var _active := false
var _discovering := false
var _discover_timer := 0.0
var _discover_count := 0
var _status := "off"
var _url := ""
var _last_error := 0
var _connect_started := 0.0
var _retry_timer := 0.0

func _ready() -> void:
	apply_settings()

func apply_settings() -> void:
	# 电视上默认打开：话筒接在树莓派上，识别结果只能靠语音网关推回来；
	# 电脑上按家长设置开关，避免误连到局域网里的网关。
	var want := (
		bool(SaveData.settings.get("speech", false))
		or OS.get_name() == "Android"
		or not SaveData.effective_gateway_url().is_empty()
	)
	if not want:
		stop_all()
		return
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN or _discovering:
		return
	var explicit_url := SaveData.effective_gateway_url()
	if explicit_url.is_empty():
		_start_discovery()
	else:
		connect_gateway(explicit_url)

func stop_all() -> void:
	disconnect_gateway()
	_stop_discovery()
	_set_status("off")

func connect_gateway(url: String) -> void:
	_url = url
	_socket = WebSocketPeer.new()
	var err := _socket.connect_to_url(url)
	if err != OK:
		_last_error = err
		push_warning("[SPEECH] connect_to_url 失败 %d: %s" % [err, url])
		_set_status("timeout")
		return
	_active = true
	_connect_started = _now()
	_set_status("connecting")
	print("[SPEECH] 连接网关 ", url)

## 当前时间（秒），用于连接超时判断。
func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0

func disconnect_gateway() -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_socket.close()
	_active = false

func gateway_url() -> String:
	return _url

func _start_discovery() -> void:
	_stop_discovery()
	_udp = PacketPeerUDP.new()
	var bind_err := _udp.bind(DISCOVER_PORT)
	if bind_err != OK:
		push_warning("UDP 发现端口绑定失败: %d" % bind_err)
		_set_status("error")
		return
	_udp.set_broadcast_enabled(true)
	_udp.set_dest_address("255.255.255.255", DISCOVER_PORT)
	_discovering = true
	_discover_timer = 0.0
	_discover_count = 0
	_set_status("searching")
	print("[SPEECH] 局域网搜索语音网关（UDP %d）" % DISCOVER_PORT)

func _stop_discovery() -> void:
	if _discovering and _udp != null:
		_udp.close()
	_discovering = false

func _process(delta: float) -> void:
	if _discovering:
		_discover_timer += delta
		if _discover_timer >= DISCOVER_INTERVAL:
			_discover_timer = 0.0
			_discover_count += 1
			_udp.put_packet(DISCOVER_REQUEST.to_utf8_buffer())
			if _discover_count >= DISCOVER_ATTEMPTS:
				_stop_discovery()
				_set_status("not_found")
		while _udp.get_available_packet_count() > 0:
			var reply := _udp.get_packet().get_string_from_utf8()
			var parts := reply.split(" ", false)
			if parts.size() >= 2 and parts[0] == DISCOVER_REPLY:
				print("[SPEECH] 发现网关 ", parts[1])
				_stop_discovery()
				connect_gateway(parts[1])
				break

	if not _active:
		# 没连上/连不上时定期重试，家长页不会一直卡在 Connecting...
		if _status in ["not_found", "offline", "timeout", "error"]:
			_retry_timer += delta
			if _retry_timer >= RETRY_INTERVAL:
				_retry_timer = 0.0
				apply_settings()
		return
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_CONNECTING and _now() - _connect_started >= CONNECT_TIMEOUT:
		# 网关进程没起或地址写错：主动放弃，交给重试逻辑
		_active = false
		_socket.close()
		_set_status("timeout")
		return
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
	if text.is_empty():
		return
	print("[SPEECH] 收到: ", text)
	speech_result.emit(text)

func status() -> String:
	return _status

func status_text() -> String:
	match _status:
		"off":
			return "Off"
		"searching":
			return "Searching..."
		"connecting":
			return "Connecting..."
		"online":
			var host := _url.trim_prefix("ws://").get_slice(":", 0)
			return "On · " + host
		"offline":
			return "Offline"
		"not_found":
			return "No gateway"
		"timeout":
			return "No gateway · retrying"
		_:
			return "Error %d" % _last_error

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

## 跟读评分：这句话里有多少词被识别出来（0~1）。幼儿口齿不清时用比例而非整句全等。
func sentence_score(spoken: String, sentence: String) -> float:
	var target := normalize(sentence)
	var said := " " + normalize(spoken) + " "
	if target.is_empty() or said.strip_edges().is_empty():
		return 0.0
	var words := target.split(" ", false)
	if words.is_empty():
		return 0.0
	var hit := 0
	for word in words:
		if said.contains(" " + word + " "):
			hit += 1
	return float(hit) / float(words.size())

func _set_status(value: String) -> void:
	if _status == value:
		return
	_status = value
	status_changed.emit(value)
