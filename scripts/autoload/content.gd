extends Node
## 内容层：商品、货架、句子全部来自 res://data/cafe_content.json，改内容不需要改代码。

const CONTENT_PATH := "res://data/cafe_content.json"

var items: Array = []
var shelves: Array = []
var item_by_id: Dictionary = {}
var orders_per_day: int = 5
var hint_after_wrong: int = 2
var gateway_url: String = ""
var joycon_url: String = ""
var api_base: String = ""
var load_error: String = ""

func _ready() -> void:
	load_content()

func load_content() -> bool:
	items.clear()
	shelves.clear()
	item_by_id.clear()
	load_error = ""
	var file := FileAccess.open(CONTENT_PATH, FileAccess.READ)
	if file == null:
		load_error = "内容配置打不开: %s" % CONTENT_PATH
		push_error(load_error)
		return false
	var raw := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		load_error = "内容配置不是合法 JSON 对象"
		push_error(load_error)
		return false
	var data: Dictionary = parsed
	orders_per_day = int(data.get("orders_per_day", 5))
	hint_after_wrong = int(data.get("hint_after_wrong", 2))
	gateway_url = str(data.get("gateway_url", "")).strip_edges()
	joycon_url = str(data.get("joycon_url", "")).strip_edges()
	api_base = str(data.get("api_base", "")).strip_edges()

	for entry in data.get("items", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item := _normalize_item(entry)
		if item.is_empty():
			continue
		items.append(item)
		item_by_id[item["id"]] = item

	for entry in data.get("shelves", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var shelf: Dictionary = entry.duplicate(true)
		var ids: Array = []
		for id in shelf.get("items", []):
			if item_by_id.has(str(id)):
				ids.append(str(id))
			else:
				push_warning("货架引用了不存在的商品: %s" % str(id))
		shelf["items"] = ids
		shelves.append(shelf)

	shelves.sort_custom(func(a, b): return int(a.get("unlock_after_orders", 0)) < int(b.get("unlock_after_orders", 0)))
	if items.is_empty():
		load_error = "内容配置里没有任何商品"
		push_error(load_error)
		return false
	return true

func _normalize_item(entry: Dictionary) -> Dictionary:
	var id := str(entry.get("id", "")).strip_edges()
	if id.is_empty():
		return {}
	var word := str(entry.get("word", id)).strip_edges()
	var sentence := str(entry.get("sentence", "I want a %s, please." % word)).strip_edges()
	var accepted: Array = []
	for value in entry.get("accepted", [word]):
		var text := str(value).strip_edges().to_lower()
		if not text.is_empty() and not accepted.has(text):
			accepted.append(text)
	if accepted.is_empty():
		accepted.append(word.to_lower())
	return {
		"id": id,
		"word": word,
		"sentence": sentence,
		"zh": str(entry.get("zh", "")),
		"accepted": accepted,
		"reward": int(entry.get("reward", 1)),
	}

func item(id: String) -> Dictionary:
	return item_by_id.get(id, {})

func shelf(id: String) -> Dictionary:
	for entry in shelves:
		if str(entry.get("id", "")) == id:
			return entry
	return {}

func items_of_shelf(shelf_data: Dictionary) -> Array:
	var out: Array = []
	for id in shelf_data.get("items", []):
		var entry: Dictionary = item_by_id.get(str(id), {})
		if not entry.is_empty():
			out.append(entry)
	return out

func unlocked_pool(unlocked_shelves: Array) -> Array:
	var pool: Array = []
	for shelf_data in shelves:
		if unlocked_shelves.has(str(shelf_data.get("id", ""))):
			pool.append_array(items_of_shelf(shelf_data))
	return pool
