extends Node
## 每日局接口：开局取 /api/tv/session，一天结束时上报 /api/tv/session/report。
## 游戏进度与复习状态都存在后端（按 device_id 区分电视），本地只缓存最近一次成功取到的局做离线兜底。

const SESSION_CACHE_PATH := "user://tv_session.json"
const PENDING_REPORT_PATH := "user://pending_report.json"
const DEFAULT_TIMEOUT := 6.0
## 结算上报超时：电视走 Wi-Fi，给足时间再判失败。
const REPORT_TIMEOUT := 12.0

var last_error := ""

## 后端地址：家长设置优先，其次读内容配置里的 api_base（电视走局域网 IP）。
func api_base() -> String:
	var saved := str(SaveData.settings.get("api_base", "")).strip_edges()
	if saved.is_empty():
		saved = Content.api_base
	return saved.strip_edges().trim_suffix("/")

func enabled() -> bool:
	return not api_base().is_empty()

## 把接口返回的相对路径拼成可请求的完整地址。
func abs_url(path: String) -> String:
	var raw := path.strip_edges()
	if raw.is_empty():
		return ""
	if raw.begins_with("http://") or raw.begins_with("https://"):
		return raw
	var base := api_base()
	if base.is_empty():
		return ""
	return base + "/" + raw.trim_prefix("/")

## 电视身份：首次启动生成一个 UUID 存进存档，之后固定用它取进度。
func device_id() -> String:
	var current := str(SaveData.settings.get("device_id", "")).strip_edges()
	if not current.is_empty():
		return current
	var hex := Crypto.new().generate_random_bytes(16).hex_encode()
	var generated := "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)
	]
	SaveData.set_setting("device_id", generated)
	return generated

## 取今天的局；网络失败时回退到上次缓存的局（标记 offline）。
func load_session(device: String = "") -> Dictionary:
	last_error = ""
	if not enabled():
		last_error = "后端地址未配置"
		return {}
	var target := device if not device.is_empty() else device_id()
	var data: Dictionary = await request_json(
		HTTPClient.METHOD_GET, "/api/tv/session?device_id=" + target.uri_encode(), null, DEFAULT_TIMEOUT
	)
	if data.is_empty():
		var cached := cached_session(target)
		if cached.is_empty():
			return {}
		cached["offline"] = true
		return cached
	data["offline"] = false
	if device.is_empty():
		_write_cache(data)
	return data

## 上报一局结算，返回后端算出的下一天（game_day / theme_day）。
## 电视上网络抖动很常见：失败先重试一次，仍失败就存本地，下次开局补报，不让孩子白玩一天。
func report_session(results: Array, device: String = "") -> Dictionary:
	last_error = ""
	if not enabled() or results.is_empty():
		return {}
	var target := device if not device.is_empty() else device_id()
	var body := {"device_id": target, "results": results}
	var data: Dictionary = await request_json(
		HTTPClient.METHOD_POST, "/api/tv/session/report", body, REPORT_TIMEOUT
	)
	if data.is_empty():
		last_error = ""
		data = await request_json(
			HTTPClient.METHOD_POST, "/api/tv/session/report", body, REPORT_TIMEOUT
		)
	if data.is_empty():
		_write_pending_report(body)
	return data

## 上次没上报成功的结算：能连上后端时补报，避免进度丢失。
func flush_pending_report() -> void:
	if not enabled() or not FileAccess.file_exists(PENDING_REPORT_PATH):
		return
	var file := FileAccess.open(PENDING_REPORT_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		_clear_pending_report()
		return
	var data: Dictionary = await request_json(
		HTTPClient.METHOD_POST, "/api/tv/session/report", parsed, REPORT_TIMEOUT
	)
	if not data.is_empty():
		_clear_pending_report()
		print("[BACKEND] 补报成功")

func _write_pending_report(body: Dictionary) -> void:
	var file := FileAccess.open(PENDING_REPORT_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("[BACKEND] 结算暂存失败: %s" % PENDING_REPORT_PATH)
		return
	file.store_string(JSON.stringify(body))
	file.close()
	print("[BACKEND] 结算暂存到本地，下次开局补报（%s）" % last_error)

func _clear_pending_report() -> void:
	if FileAccess.file_exists(PENDING_REPORT_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PENDING_REPORT_PATH))

## 是否有还没补报成功的结算。
func has_pending_report() -> bool:
	return FileAccess.file_exists(PENDING_REPORT_PATH)

## 家长页进度：当前主题、主题内第几天、待复习词语句数。
func load_progress(device: String = "") -> Dictionary:
	last_error = ""
	if not enabled():
		last_error = "后端地址未配置"
		return {}
	var target := device if not device.is_empty() else device_id()
	return await request_json(
		HTTPClient.METHOD_GET, "/api/tv/progress?device_id=" + target.uri_encode(), null, DEFAULT_TIMEOUT
	)

func request_json(method: int, path: String, body: Variant = null, timeout: float = DEFAULT_TIMEOUT) -> Dictionary:
	if not enabled():
		last_error = "后端地址未配置"
		return {}
	var http := HTTPRequest.new()
	http.timeout = timeout
	add_child(http)
	var headers := PackedStringArray(["Accept: application/json"])
	var payload := ""
	if body != null:
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	var err := http.request(abs_url(path), headers, method, payload)
	if err != OK:
		http.queue_free()
		last_error = "请求创建失败: %d" % err
		push_warning("[BACKEND] 请求创建失败 %d: %s" % [err, path])
		return {}
	var response: Array = await http.request_completed
	http.queue_free()
	var code := int(response[1])
	var text := (response[3] as PackedByteArray).get_string_from_utf8()
	if code < 200 or code >= 300:
		last_error = "HTTP %d %s" % [code, text.left(160)]
		push_warning("[BACKEND] %s -> %s" % [path, last_error])
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "返回不是 JSON 对象"
		return {}
	return parsed

## 问候顾客的口语回答判定：ASR 文本交给后端模型判断是否说得过去；失败返回空字典。
func check_reply(question: String, expected: String, answer: String) -> Dictionary:
	last_error = ""
	if not enabled() or answer.strip_edges().is_empty():
		return {}
	return await request_json(HTTPClient.METHOD_POST, "/api/tv/reply-check", {
		"question": question,
		"expected": expected,
		"answer": answer,
	}, 4.0)

## 录音（WAV 字节）交后端转写成文字，供问候顾客的口语作答判定；失败返回空串。
func transcribe_wav(wav: PackedByteArray, lang: String = "en") -> String:
	last_error = ""
	if not enabled() or wav.is_empty():
		return ""
	var data: Dictionary = await request_json(HTTPClient.METHOD_POST, "/api/speaking/transcribe-base64", {
		"audio": Marshalls.raw_to_base64(wav),
		"mime": "audio/wav",
		"lang": lang,
	}, 20.0)
	return str(data.get("text", "")).strip_edges()

## 把接口的顾客数组转成游戏内的订单数据（与 cafe_content.json 的 item 结构对齐）。
func items_from_session(session: Dictionary) -> Array:
	var out: Array = []
	for raw in session.get("customers", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var customer: Dictionary = raw
		var word: Dictionary = {}
		if typeof(customer.get("word")) == TYPE_DICTIONARY:
			word = customer["word"]
		var lemma := str(word.get("lemma", "")).strip_edges()
		var word_id := 0
		if not word.is_empty():
			word_id = int(word.get("id", 0))
		var sentence := str(customer.get("text", "")).strip_edges()
		if sentence.is_empty() and not lemma.is_empty():
			sentence = "I want a %s, please." % lemma
		var kind := str(customer.get("kind", "review"))
		out.append({
			"id": lemma,
			"word": lemma,
			"sentence": sentence,
			"zh": str(word.get("chinese_mean", "")),
			"accepted": [] if lemma.is_empty() else [lemma.to_lower()],
			"reward": 1,
			"word_id": word_id,
			"template_id": int(customer.get("template_id", 0)),
			"image_url": str(word.get("image_url", "")),
			"audio_url": str(word.get("audio_url", "")),
			"sentence_audio_url": str(customer.get("audio_url", "")),
			"kind": kind,
			"is_new": kind != "review",
			"sentence_is_new": bool(customer.get("sentence_is_new", false)),
			"function_code": str(customer.get("function_code", "")),
		})
	return out

func session_meta(session: Dictionary) -> Dictionary:
	return {
		"theme_code": str(session.get("theme_code", "")),
		"theme_title": str(session.get("theme_title", "")),
		"theme_day": int(session.get("theme_day", 1)),
		"game_day": int(session.get("game_day", 1)),
	}

func cached_session(device: String = "") -> Dictionary:
	if not FileAccess.file_exists(SESSION_CACHE_PATH):
		return {}
	var file := FileAccess.open(SESSION_CACHE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	var expected := device if not device.is_empty() else device_id()
	if str(data.get("device_id", "")) != expected:
		return {}
	return data

func _write_cache(data: Dictionary) -> void:
	var copy := data.duplicate(true)
	copy.erase("offline")
	var file := FileAccess.open(SESSION_CACHE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("[BACKEND] 局缓存写入失败: %s" % SESSION_CACHE_PATH)
		return
	file.store_string(JSON.stringify(copy))
	file.close()
