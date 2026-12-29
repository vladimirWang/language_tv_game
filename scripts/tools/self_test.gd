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
	_check(SaveData.stars == 0, "试错后选对不再给星")
	_check(session.day_orders_done == 1, "选对推进订单进度")

	for index in 4:
		session.next_order()
		if session.current.is_empty():
			break
		session.choose(Content.item(str(session.current.get("id", ""))))
	_check(counter["correct"] == 5, "完成 5 个正确订单，实际 %d" % counter["correct"])
	_check(SaveData.stars == 4, "其余 4 单第一次就对共 4 星，实际 %d" % SaveData.stars)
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
	_check(Speech.sentence_score("I want a apple", "I want an apple please") > 0.5, "跟读按比例评分：认出大部分词即通过")
	_check(Speech.sentence_score("hello", "I want an apple") == 0.0, "完全没对上句子得 0 分")

	print("[SELFTEST] ---- backend plan ----")
	var plan: Array = [
		{"id": "mouth", "word": "mouth", "sentence": "I want some mouth, please.", "word_id": 279, "template_id": 4, "kind": "new_word", "is_new": true, "sentence_is_new": false},
		{"id": "", "word": "", "sentence": "How are you?", "word_id": 0, "template_id": 2, "kind": "new_sentence", "is_new": true, "sentence_is_new": true},
		{"id": "hand", "word": "hand", "sentence": "Can I have hand?", "word_id": 280, "template_id": 3, "kind": "review", "is_new": false, "sentence_is_new": false},
	]
	var day := {"finished": false, "results": [], "new_words": [], "new_phrases": []}
	var backend_session := ShopSession.new(7)
	backend_session.day_finished.connect(func(summary):
		day["finished"] = true
		day["results"] = summary.get("results", [])
		day["new_words"] = summary.get("new_words", [])
		day["new_phrases"] = summary.get("new_phrases", []))
	backend_session.set_plan(plan, {"game_day": 3, "theme_title": "Test"}, true)
	backend_session.start_day()
	_check(backend_session.backend_mode(), "后端局进入后端模式")
	_check(backend_session.orders_target == 3, "订单数等于今日顾客数")
	_check(backend_session.day_number == 3, "游戏天以后端返回为准")
	_check(backend_session.choose({"id": "hand"}) == ShopSession.Result.WRONG, "后端局点错返回 WRONG")
	_check(backend_session.choose({"id": "mouth"}) == ShopSession.Result.CORRECT, "后端局点对返回 CORRECT")
	_check(
		backend_session.day_results.size() == 1
			and not bool(backend_session.day_results[0].get("word_ok", true))
			and bool(backend_session.day_results[0].get("sentence_ok", false)),
		"点错过的顾客词失败、句子默认成功"
	)
	backend_session.next_order()
	_check(str(backend_session.current.get("id", "")).is_empty(), "第二位是纯问候顾客")
	_check(backend_session.choose({"id": "mouth"}) == ShopSession.Result.IGNORED, "问候顾客选商品不判错")
	_check(backend_session.complete_greeting() == ShopSession.Result.GREETED, "问候顾客听完即算完成")
	backend_session.next_order()
	backend_session.choose({"id": "hand"})
	backend_session.set_last_sentence_ok(false)
	_check(
		bool(backend_session.day_results[2].get("word_ok", false))
			and not bool(backend_session.day_results[2].get("sentence_ok", true)),
		"跟读失败只影响句子，不动词"
	)
	backend_session.next_order()
	_check(bool(day["finished"]), "接待完今日顾客触发日结")
	var results: Array = day["results"]
	_check(results.size() == 5, "结算把词与句拆成两条结果，实际 %d 条" % results.size())
	_check(_result_ok(results, 279, 0) == false, "点错过的词上报 ok=false")
	_check(_result_ok(results, 0, 4) == true, "句子默认按成功上报")
	_check(_result_ok(results, 280, 0) == true, "答对的词上报 ok=true")
	_check(_result_ok(results, 0, 3) == false, "跟读失败的句子上报 ok=false")
	_check((day["new_words"] as Array).size() == 1, "只把新词顾客的词算进今日新词")
	_check((day["new_phrases"] as Array).size() == 1, "新句式顾客的句子算进今日新句")
	backend_session.mark_reported({"game_day": 4, "theme_day": 2, "theme_code": "t", "theme_title": "T"})
	_check(not backend_session.plan_needs_report, "上报后不再重复上报")
	_check(backend_session.plan_meta.get("game_day", 0) == 4, "上报后游戏天推进")

	print("[SELFTEST] ---- session mapping ----")
	var payload := {
		"theme_code": "t",
		"theme_title": "T",
		"theme_day": 2,
		"game_day": 5,
		"customers": [
			{
				"index": 1, "kind": "new_word", "template_id": 4, "function_code": "order.want",
				"text": "I want some mouth, please.", "audio_url": "", "sentence_is_new": true,
				"word": {"id": 279, "lemma": "mouth", "chinese_mean": "嘴",
					"image_url": "/api/vocab/image/a.webp", "audio_url": "/api/vocab/audio/b.mp3"},
			},
			{"index": 2, "kind": "review", "template_id": 2, "function_code": "greet.how",
				"text": "How are you?", "audio_url": "", "sentence_is_new": false},
		],
	}
	var mapped := Backend.items_from_session(payload)
	_check(mapped.size() == 2, "顾客映射数量，实际 %d" % mapped.size())
	_check(str(mapped[0].get("id", "")) == "mouth" and int(mapped[0].get("word_id", 0)) == 279, "映射出商品与词条 id")
	_check(bool(mapped[0].get("is_new", false)) and str(mapped[0].get("kind", "")) == "new_word", "新内容标记正确")
	_check(bool(mapped[0].get("sentence_is_new", false)), "映射出句子是否为新")
	_check(str(mapped[1].get("id", "")).is_empty(), "问候顾客不带商品")
	_check(int(Backend.session_meta(payload).get("game_day", 0)) == 5, "读到游戏天")

	_restore_save(backup)
	print("[SELFTEST] passed=%d failed=%d" % [_passed, _failed])
	return _failed == 0

static func _pick_other_item(target_id: String) -> Dictionary:
	for entry in Content.items:
		if str(entry.get("id", "")) != target_id:
			return entry
	return {}

## 在结算结果里找某条词/句的 ok；找不到返回 null。
static func _result_ok(results: Array, word_id: int, template_id: int) -> Variant:
	for entry in results:
		if int(entry.get("word_id", 0)) == word_id and int(entry.get("template_id", 0)) == template_id:
			return bool(entry.get("ok", true))
	return null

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
