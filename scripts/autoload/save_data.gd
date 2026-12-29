extends Node
## 本地存档：星星、解锁进度、每个词的答对/答错次数、家长设置。只写本地 user://，不联网。

const SAVE_PATH := "user://dongdong_save.json"
const SAVE_VERSION := 1

var stars: int = 0
var orders_completed: int = 0
var total_correct: int = 0
var total_wrong: int = 0
var day_index: int = 1
var unlocked_shelves: Array = []
var word_stats: Dictionary = {}
var settings: Dictionary = {}
## 真实日期（YYYY-MM-DD）→ {max, min, seconds}：家长日历用。
var day_log: Dictionary = {}

func _ready() -> void:
	load_save()

func default_settings() -> Dictionary:
	return {
		"voice": true,
		"speech": false,
		"motion": false,
		"gateway_url": "",
		"joycon_url": "",
		"api_base": "",
		"device_id": "",
		"orders_per_day": 0,
	}

func default_shelves() -> Array:
	var out: Array = []
	for shelf_data in Content.shelves:
		if int(shelf_data.get("unlock_after_orders", 0)) <= 0:
			out.append(str(shelf_data.get("id", "")))
	return out

func load_save() -> void:
	stars = 0
	orders_completed = 0
	total_correct = 0
	total_wrong = 0
	day_index = 1
	word_stats = {}
	settings = default_settings()
	unlocked_shelves = default_shelves()
	day_log = {}

	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("存档读取失败: %s" % SAVE_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("存档格式异常，已忽略")
		return
	var data: Dictionary = parsed
	if int(data.get("version", 0)) > SAVE_VERSION:
		push_warning("存档版本比程序新，按兼容方式读取")
	stars = int(data.get("stars", 0))
	orders_completed = int(data.get("orders_completed", 0))
	total_correct = int(data.get("total_correct", 0))
	total_wrong = int(data.get("total_wrong", 0))
	day_index = max(1, int(data.get("day_index", 1)))
	var saved_shelves: Variant = data.get("unlocked_shelves", [])
	if typeof(saved_shelves) == TYPE_ARRAY:
		unlocked_shelves = []
		for id in saved_shelves:
			if not str(id).is_empty():
				unlocked_shelves.append(str(id))
	var saved_stats: Variant = data.get("word_stats", {})
	if typeof(saved_stats) == TYPE_DICTIONARY:
		word_stats = saved_stats
	var saved_log: Variant = data.get("day_log", {})
	if typeof(saved_log) == TYPE_DICTIONARY:
		day_log = saved_log
	var saved_settings: Variant = data.get("settings", {})
	if typeof(saved_settings) == TYPE_DICTIONARY:
		for key in saved_settings.keys():
			settings[key] = saved_settings[key]
	# 内容配置新增的免费货架自动补上
	for id in default_shelves():
		if not unlocked_shelves.has(id):
			unlocked_shelves.append(id)

func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"stars": stars,
		"orders_completed": orders_completed,
		"total_correct": total_correct,
		"total_wrong": total_wrong,
		"day_index": day_index,
		"unlocked_shelves": unlocked_shelves,
		"word_stats": word_stats,
		"settings": settings,
		"day_log": day_log,
	}

func save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("存档写入失败: %s" % SAVE_PATH)
		return
	file.store_string(JSON.stringify(to_dict(), "  "))
	file.close()

func effective_gateway_url() -> String:
	var saved := str(settings.get("gateway_url", "")).strip_edges()
	if not saved.is_empty():
		return saved
	return Content.gateway_url

func effective_joycon_url() -> String:
	var saved := str(settings.get("joycon_url", "")).strip_edges()
	if not saved.is_empty():
		return saved
	return Content.joycon_url

func effective_orders_per_day() -> int:
	var custom := int(settings.get("orders_per_day", 0))
	return custom if custom > 0 else Content.orders_per_day

func add_stars(amount: int) -> void:
	stars = max(0, stars + amount)
	save()

func record_answer(item_id: String, correct: bool) -> void:
	var stat: Dictionary = word_stats.get(item_id, {"correct": 0, "wrong": 0})
	if correct:
		stat["correct"] = int(stat.get("correct", 0)) + 1
		total_correct += 1
	else:
		stat["wrong"] = int(stat.get("wrong", 0)) + 1
		total_wrong += 1
	word_stats[item_id] = stat
	save()

func record_order_done() -> void:
	orders_completed += 1
	save()

func record_day_done() -> void:
	day_index += 1
	save()

## 今天的真实日期，日历按这个分组。
func today_key() -> String:
	return Time.get_date_string_from_system()

## 记一局得到的星：更新当天最高/最低星数。
func log_day_stars(amount: int) -> void:
	var key := today_key()
	var entry: Dictionary = day_log.get(key, {})
	if entry.is_empty():
		entry = {"max": amount, "min": amount}
	else:
		entry["max"] = maxi(int(entry.get("max", amount)), amount)
		entry["min"] = mini(int(entry.get("min", amount)), amount)
	day_log[key] = entry
	save()

## 累加当天在经营界面的时长（秒）。
func log_play_seconds(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var key := today_key()
	var entry: Dictionary = day_log.get(key, {})
	entry["seconds"] = float(entry.get("seconds", 0.0)) + seconds
	day_log[key] = entry
	save()

func day_entry(key: String) -> Dictionary:
	var raw: Variant = day_log.get(key, {})
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

func is_shelf_unlocked(shelf_id: String) -> bool:
	return unlocked_shelves.has(shelf_id)

func unlock_shelf(shelf_id: String) -> void:
	if unlocked_shelves.has(shelf_id):
		return
	unlocked_shelves.append(shelf_id)
	save()

func reset_progress() -> void:
	stars = 0
	orders_completed = 0
	total_correct = 0
	total_wrong = 0
	day_index = 1
	word_stats = {}
	unlocked_shelves = default_shelves()
	day_log = {}
	save()

func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	save()
