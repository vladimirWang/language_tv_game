class_name ShopSession
extends RefCounted
## 一局/一天的订单逻辑，纯数据，不碰界面，方便 headless 自检。
## 规则：无失败惩罚；选错不扣分，只重复目标词并累计 attempts（供界面给提示）。
## 后端模式：今日顾客来自 /api/tv/session，按顺序出单，结束时把每个顾客的成败攒进 results 供上报。

enum Result { CORRECT, WRONG, IGNORED, GREETED }

signal order_started(order: Dictionary)
signal order_resolved(result: int, order: Dictionary, chosen: Dictionary)
signal day_finished(summary: Dictionary)
signal shelf_unlocked(shelf: Dictionary)

var orders_target := 5
var hint_after := 2
var day_number := 1
var day_orders_done := 0
var day_stars := 0
var day_correct := 0
var day_wrong := 0
var attempts := 0
var current: Dictionary = {}
var finished := false
## 最近一单实际拿到的星：第一次就对才有，界面用它决定要不要飘 +1。
var last_reward := 0

## 后端今日局：plan 里每个元素是一个顾客（结构与 cafe_content.json 的商品一致）。
var plan: Array = []
var plan_meta: Dictionary = {}
var plan_needs_report := false
var day_results: Array = []
var day_new_words: Array = []
var day_new_phrases: Array = []

var _rng := RandomNumberGenerator.new()
var _recent: Array = []

func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	orders_target = SaveData.effective_orders_per_day()
	hint_after = Content.hint_after_wrong

## 是否使用后端今日局（否则退回本地随机内容）。
func backend_mode() -> bool:
	return not plan.is_empty()

## 今天要接待的顾客数（开局前也可靠它排队列）。
func day_customer_count() -> int:
	return plan.size() if backend_mode() else SaveData.effective_orders_per_day()

func set_plan(items: Array, meta: Dictionary, needs_report: bool) -> void:
	plan = items.duplicate(true)
	plan_meta = meta.duplicate(true)
	plan_needs_report = needs_report
	day_results.clear()
	day_new_words.clear()
	day_new_phrases.clear()

func clear_plan() -> void:
	plan.clear()
	plan_meta.clear()
	plan_needs_report = false
	day_results.clear()
	day_new_words.clear()
	day_new_phrases.clear()

## 上报成功后记住结果：本局不再重复上报，天数以后端返回为准。
func mark_reported(result: Dictionary) -> void:
	plan_needs_report = false
	if result.is_empty():
		return
	plan_meta["game_day"] = int(result.get("game_day", plan_meta.get("game_day", 1)))
	plan_meta["theme_day"] = int(result.get("theme_day", plan_meta.get("theme_day", 1)))
	plan_meta["theme_code"] = str(result.get("theme_code", plan_meta.get("theme_code", "")))
	plan_meta["theme_title"] = str(result.get("theme_title", plan_meta.get("theme_title", "")))

func start_day() -> void:
	if backend_mode():
		day_number = int(plan_meta.get("game_day", 1))
		orders_target = plan.size()
	else:
		day_number = SaveData.day_index
		orders_target = SaveData.effective_orders_per_day()
	day_orders_done = 0
	day_stars = 0
	day_correct = 0
	day_wrong = 0
	attempts = 0
	current = {}
	finished = false
	day_results.clear()
	day_new_words.clear()
	day_new_phrases.clear()
	_recent.clear()
	next_order()

func next_order() -> void:
	if finished:
		return
	if day_orders_done >= orders_target:
		_finish_day()
		return
	if backend_mode():
		current = plan[day_orders_done].duplicate(true)
	else:
		current = _pick_item()
	attempts = 0
	if current.is_empty():
		_finish_day()
		return
	order_started.emit(current)

func choose(item: Dictionary) -> int:
	if finished or current.is_empty():
		return Result.IGNORED
	# 纯问候顾客没有商品要点，选货架不算答错
	if backend_mode() and str(current.get("id", "")).is_empty():
		return Result.IGNORED
	var chosen_id := str(item.get("id", ""))
	var target_id := str(current.get("id", ""))
	if chosen_id == target_id:
		var order_snapshot := current.duplicate(true)
		# 第一次就选对才给星，试错后选对不再计星
		var reward := int(current.get("reward", 1)) if attempts == 0 else 0
		if reward > 0:
			SaveData.add_stars(reward)
			day_stars += reward
		last_reward = reward
		SaveData.record_answer(target_id, true)
		SaveData.record_order_done()
		day_correct += 1
		day_orders_done += 1
		_record_result(order_snapshot, attempts == 0)
		_record_new_content(order_snapshot)
		current = {}
		order_resolved.emit(Result.CORRECT, order_snapshot, item.duplicate(true))
		if backend_mode():
			return Result.CORRECT
		for shelf_data in _collect_unlocks():
			shelf_unlocked.emit(shelf_data)
		return Result.CORRECT
	SaveData.record_answer(target_id, false)
	day_wrong += 1
	attempts += 1
	order_resolved.emit(Result.WRONG, current.duplicate(true), item.duplicate(true))
	return Result.WRONG

## 纯问候顾客听完即完成，不计选错；答对口语（answered=true）同样得 1 星。
func complete_greeting(answered: bool = false) -> int:
	if finished or current.is_empty():
		return Result.IGNORED
	if not str(current.get("id", "")).is_empty():
		return Result.IGNORED
	var order_snapshot := current.duplicate(true)
	if answered:
		SaveData.add_stars(1)
		day_stars += 1
	last_reward = 1 if answered else 0
	SaveData.record_order_done()
	day_correct += 1
	day_orders_done += 1
	_record_result(order_snapshot, true)
	_record_new_content(order_snapshot)
	current = {}
	order_resolved.emit(Result.GREETED, order_snapshot, {})
	return Result.GREETED

func hint_visible() -> bool:
	return attempts >= hint_after

func _finish_day() -> void:
	finished = true
	current = {}
	day_finished.emit({
		"day": day_number,
		"orders": day_orders_done,
		"stars": day_stars,
		"correct": day_correct,
		"wrong": day_wrong,
		"results": _report_payload(),
		"new_words": day_new_words.duplicate(true),
		"new_phrases": day_new_phrases.duplicate(true),
	})

## 点错只影响词、跟读失败只影响句子，所以上报时把两者拆成两条结果。
func _report_payload() -> Array:
	var out: Array = []
	for entry in day_results:
		var word_id := int(entry.get("word_id", 0))
		var template_id := int(entry.get("template_id", 0))
		if word_id > 0:
			out.append({"word_id": word_id, "template_id": 0, "ok": bool(entry.get("word_ok", true))})
		if template_id > 0:
			out.append({"word_id": 0, "template_id": template_id, "ok": bool(entry.get("sentence_ok", true))})
	return out

func _record_result(order: Dictionary, ok: bool) -> void:
	if not backend_mode():
		return
	day_results.append({
		"word_id": int(order.get("word_id", 0)),
		"template_id": int(order.get("template_id", 0)),
		"word_ok": ok,
		"sentence_ok": true,
	})

## 跟读结果回填到最近一个顾客：语音识别对不上才算句子失败，没听到仍记成功。
func set_last_sentence_ok(ok: bool) -> void:
	if day_results.is_empty():
		return
	day_results[day_results.size() - 1]["sentence_ok"] = ok

## 新词看 kind=new_word（后端保证这一位是今天的新词），新句子看接口给的 sentence_is_new。
func _record_new_content(order: Dictionary) -> void:
	if not backend_mode():
		return
	if str(order.get("kind", "")) == "new_word" and not str(order.get("word", "")).is_empty():
		day_new_words.append(str(order.get("word", "")))
	if bool(order.get("sentence_is_new", false)) and not str(order.get("sentence", "")).is_empty():
		day_new_phrases.append(str(order.get("sentence", "")))

func _pick_item() -> Dictionary:
	var pool: Array = Content.unlocked_pool(SaveData.unlocked_shelves)
	if pool.is_empty():
		push_error("没有可用商品，请检查内容配置与解锁进度")
		return {}
	var candidates: Array = []
	for entry in pool:
		if not _recent.has(str(entry.get("id", ""))):
			candidates.append(entry)
	if candidates.is_empty():
		candidates = pool
	var picked: Dictionary = candidates[_rng.randi_range(0, candidates.size() - 1)]
	_recent.append(str(picked.get("id", "")))
	var keep: int = max(1, pool.size() - 1)
	while _recent.size() > keep:
		_recent.pop_front()
	return picked

func _collect_unlocks() -> Array:
	var unlocked: Array = []
	for shelf_data in Content.shelves:
		var shelf_id := str(shelf_data.get("id", ""))
		if SaveData.is_shelf_unlocked(shelf_id):
			continue
		if SaveData.orders_completed >= int(shelf_data.get("unlock_after_orders", 0)):
			SaveData.unlock_shelf(shelf_id)
			unlocked.append(shelf_data)
	return unlocked
