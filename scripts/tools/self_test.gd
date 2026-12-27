extends RefCounted
## headless 自检：验证内容配置、存档读写、订单判定、解锁与语音匹配。
## 运行：godot --headless --path . -- --selftest

static var _passed := 0
static var _failed := 0

static func run() -> bool:
	_passed = 0
	_failed = 0
	var backup := _snapshot_save()

	print("[SELFTEST] ---- content ----")
	_check(Content.load_error.is_empty(), "内容配置无加载错误: " + Content.load_error)
	_check(Content.items.size() >= 12, "商品数量 >= 12，实际 %d" % Content.items.size())
	_check(Content.shelves.size() >= 3, "货架数量 >= 3，实际 %d" % Content.shelves.size())
	var content_ok := true
	for entry in Content.items:
		var word := str(entry.get("word", "")).to_lower()
		var sentence := str(entry.get("sentence", "")).to_lower()
		if word.is_empty() or not sentence.contains(word):
			content_ok = false
			print("[SELFTEST] 句子与单词不匹配: %s / %s" % [word, sentence])
	_check(content_ok, "每个商品的句子都包含目标词")

	print("[SELFTEST] ---- session ----")
	SaveData.reset_progress()
	var counter := {"started": 0, "correct": 0, "wrong": 0, "finished": 0, "unlocked": []}
	var session := ShopSession.new(20261227)
	session.order_started.connect(func(_order): counter["started"] += 1)
	session.order_resolved.connect(func(result, _order, _chosen):
		if result == ShopSession.Result.CORRECT:
			counter["correct"] += 1
		else:
			counter["wrong"] += 1)
	session.day_finished.connect(func(_summary): counter["finished"] += 1)
	session.shelf_unlocked.connect(func(shelf): counter["unlocked"].append(str(shelf.get("id", ""))))

	session.start_day()
	_check(counter["started"] == 1, "开局只产生 1 个订单，实际 %d" % counter["started"])
	_check(session.orders_target == SaveData.effective_orders_per_day(), "订单数与设置一致")

	var target_id := str(session.current.get("id", ""))
	var wrong_item := _pick_other_item(target_id)
	var wrong_result := session.choose(wrong_item)
	_check(wrong_result == ShopSession.Result.WRONG, "选错返回 WRONG")
	_check(SaveData.stars == 0, "选错不扣星也不加星")
	_check(session.day_orders_done == 0, "选错不推进订单进度")
	_check(session.attempts == 1, "选错累计尝试次数")
	_check(str(session.current.get("id", "")) == target_id, "选错后订单不变")

	var correct_item := Content.item(target_id)
	_check(session.choose(correct_item) == ShopSession.Result.CORRECT, "选对返回 CORRECT")
	_check(SaveData.stars == 1, "选对得 1 星")
	_check(session.day_orders_done == 1, "选对推进订单进度")

	for index in 4:
		session.next_order()
		if session.current.is_empty():
			break
		session.choose(Content.item(str(session.current.get("id", ""))))
	_check(counter["correct"] == 5, "完成 5 个正确订单，实际 %d" % counter["correct"])
	_check(not session.finished, "第 5 单后还未日结")
	session.next_order()
	_check(counter["finished"] == 1, "触发日结")
	_check(SaveData.is_shelf_unlocked("shelf_food"), "累计 5 单解锁 Food 货架")
	_check(counter["unlocked"].has("shelf_food"), "解锁事件已广播")

	print("[SELFTEST] ---- save ----")
	SaveData.stars = 42
	SaveData.save()
	SaveData.stars = 0
	SaveData.load_save()
	_check(SaveData.stars == 42, "存档读回星星数")
	_check(SaveData.orders_completed == 5, "存档读回累计订单数")
	_check(SaveData.is_shelf_unlocked("shelf_food"), "存档读回解锁货架")

	print("[SELFTEST] ---- speech ----")
	_check(Speech.normalize("An Apple!") == "an apple", "语音文本归一化")
	_check(Speech.matches("apple", ["apple"]), "单词级匹配")
	_check(Speech.matches("I want an apple please", ["apple"]), "句子中的目标词匹配")
	_check(not Speech.matches("orange", ["apple"]), "不相关词不误判")

	_restore_save(backup)
	print("[SELFTEST] passed=%d failed=%d" % [_passed, _failed])
	return _failed == 0

static func _pick_other_item(target_id: String) -> Dictionary:
	for entry in Content.items:
		if str(entry.get("id", "")) != target_id:
			return entry
	return {}

static func _check(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("[SELFTEST] PASS %s" % description)
	else:
		_failed += 1
		print("[SELFTEST] FAIL %s" % description)

static func _snapshot_save() -> Dictionary:
	var path := SaveData.SAVE_PATH
	if not FileAccess.file_exists(path):
		return {"existed": false, "text": ""}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"existed": false, "text": ""}
	var text := file.get_as_text()
	file.close()
	return {"existed": true, "text": text}

static func _restore_save(backup: Dictionary) -> void:
	var path := SaveData.SAVE_PATH
	if bool(backup.get("existed", false)):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(str(backup.get("text", "")))
			file.close()
		SaveData.load_save()
	else:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		SaveData.load_save()
