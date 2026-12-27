class_name ShopSession
extends RefCounted
## 一局/一天的订单逻辑，纯数据，不碰界面，方便 headless 自检。
## 规则：无失败惩罚；选错不扣分，只重复目标词并累计 attempts（供界面给提示）。

enum Result { CORRECT, WRONG, IGNORED }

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

var _rng := RandomNumberGenerator.new()
var _recent: Array = []

func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	orders_target = SaveData.effective_orders_per_day()
	hint_after = Content.hint_after_wrong

func start_day() -> void:
	day_number = SaveData.day_index
	orders_target = SaveData.effective_orders_per_day()
	day_orders_done = 0
	day_stars = 0
	day_correct = 0
	day_wrong = 0
	attempts = 0
	current = {}
	finished = false
	_recent.clear()
	next_order()

func next_order() -> void:
	if finished:
		return
	if day_orders_done >= orders_target:
		finished = true
		current = {}
		day_finished.emit({
			"day": day_number,
			"orders": day_orders_done,
			"stars": day_stars,
			"correct": day_correct,
			"wrong": day_wrong,
		})
		return
	current = _pick_item()
	attempts = 0
	if current.is_empty():
		finished = true
		day_finished.emit({"day": day_number, "orders": day_orders_done, "stars": day_stars, "correct": day_correct, "wrong": day_wrong})
		return
	order_started.emit(current)

func choose(item: Dictionary) -> int:
	if finished or current.is_empty():
		return Result.IGNORED
	var chosen_id := str(item.get("id", ""))
	var target_id := str(current.get("id", ""))
	if chosen_id == target_id:
		var reward := int(current.get("reward", 1))
		var order_snapshot := current.duplicate(true)
		SaveData.add_stars(reward)
		SaveData.record_answer(target_id, true)
		SaveData.record_order_done()
		day_stars += reward
		day_correct += 1
		day_orders_done += 1
		current = {}
		order_resolved.emit(Result.CORRECT, order_snapshot, item.duplicate(true))
		for shelf_data in _collect_unlocks():
			shelf_unlocked.emit(shelf_data)
		return Result.CORRECT
	SaveData.record_answer(target_id, false)
	day_wrong += 1
	attempts += 1
	order_resolved.emit(Result.WRONG, current.duplicate(true), item.duplicate(true))
	return Result.WRONG

func hint_visible() -> bool:
	return attempts >= hint_after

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
