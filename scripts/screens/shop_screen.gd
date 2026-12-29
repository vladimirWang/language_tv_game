extends ScreenBase
## 营业界面：顾客点单 → 遥控器在货架里选商品 → 正确得星星 → 当日顾客接待完日结并上报后端。
## 顾客与商品来自后端 /api/tv/session（后端不可用时退回本地随机内容）。

const SLOT_SIZE := Vector2(150, 138)
const SLOT_LEFT := 606.0
const SLOT_GAP := 8.0
const SLOT_TOP_OFFSET := 10.0
const BOARD_LEFT := 590.0
const BOARD_TOPS := [88.0, 254.0, 478.0]
const LISTEN_DELAY := 1.6
const ROW_CAPACITY := 4

var session: ShopSession

var _slot_root: Control
var _slots: Array = []
var _focus_index := 0
var _focus_enabled := false
var _busy := true

var _customer: CustomerView
var _bubble: PanelContainer
var _bubble_tail: Panel
var _bubble_icon: ItemIcon
var _bubble_text: Label
var _bubble_caption: Label
var _stars_label: Label
var _info_label: Label
var _toast: Label
var _summary_layer: Control
var _summary_hint: Label

var _current_order: Dictionary = {}
var _pending_unlocks: Array = []
var _reporting := false
var _bubble_token := 0
var _next_plan: Dictionary = {}

func _ready() -> void:
	_build()
	session = GameFlow.session
	if session == null:
		session = GameFlow.start_session()
	session.order_started.connect(_on_order_started)
	session.order_resolved.connect(_on_order_resolved)
	session.day_finished.connect(_on_day_finished)
	session.shelf_unlocked.connect(_on_shelf_unlocked)
	Speech.speech_result.connect(_on_speech_result)
	await _ensure_day_plan()
	if not is_inside_tree():
		return
	_rebuild_shelves()
	_update_hud()
	session.start_day()

func _build() -> void:
	add_child(ShopBackdrop.new())

	_customer = CustomerView.new(UiKit.MINT)
	_customer.position = Vector2(150, 330)
	_customer.size = Vector2(200, 330)
	add_child(_customer)

	_slot_root = Control.new()
	UiKit.fill(_slot_root)
	_slot_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slot_root)

	_build_bubble()
	_build_hud()

	_toast = UiKit.label("", 26, UiKit.DARK)
	_toast.position = Vector2(0, 590)
	_toast.size = Vector2(1280, 36)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.outlined(_toast, 8, UiKit.WHITE)
	_toast.modulate.a = 0.0
	add_child(_toast)

func _build_bubble() -> void:
	_bubble = UiKit.panel(UiKit.PAPER, 26, Color("E2C6A6"), 5)
	_bubble.position = Vector2(56, 92)
	_bubble.size = Vector2(430, 214)
	add_child(_bubble)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_bubble.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)

	_bubble_icon = ItemIcon.new("", 116)
	_bubble_icon.custom_minimum_size = Vector2(116, 116)
	row.add_child(_bubble_icon)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)

	_bubble_caption = UiKit.label("Customer says", 20, Color("A98563"))
	column.add_child(_bubble_caption)

	_bubble_text = UiKit.label("", 29, UiKit.DARK)
	_bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_text.custom_minimum_size = Vector2(250, 0)
	_bubble_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_bubble_text)

	_bubble_tail = Panel.new()
	_bubble_tail.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PAPER, 6, Color("E2C6A6"), 4))
	_bubble_tail.size = Vector2(34, 34)
	_bubble_tail.position = Vector2(300, 316)
	_bubble_tail.rotation = PI * 0.25
	_bubble_tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bubble_tail)

func _build_hud() -> void:
	var star_panel := UiKit.panel(UiKit.PAPER, 22, Color("EBD7BE"), 3)
	star_panel.position = Vector2(48, 26)
	add_child(star_panel)
	var star_row := HBoxContainer.new()
	star_row.add_theme_constant_override("separation", 8)
	star_panel.add_child(star_row)
	var star_icon := StarIcon.new(40)
	star_icon.size = Vector2(40, 40)
	star_row.add_child(star_icon)
	_stars_label = UiKit.label("0", 34, UiKit.COFFEE)
	star_row.add_child(_stars_label)

	_info_label = UiKit.label("", 30, UiKit.DARK)
	_info_label.position = Vector2(700, 26)
	_info_label.size = Vector2(492, 46)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UiKit.outlined(_info_label, 8, UiKit.WHITE)
	add_child(_info_label)

	var hint_panel := UiKit.panel(Color(1, 1, 1, 0.82), 20, Color("EBD7BE"), 3)
	hint_panel.position = Vector2(300, 630)
	add_child(hint_panel)
	var hint := UiKit.label("D-pad: choose        OK: confirm        Back: menu", 24, Color("8C6A55"))
	hint_panel.add_child(hint)

func _rebuild_shelves() -> void:
	for child in _slot_root.get_children():
		child.queue_free()
	_slots.clear()
	if session != null and session.backend_mode():
		_build_plan_shelves()
		return
	for row in Content.shelves.size():
		if row >= BOARD_TOPS.size():
			push_warning("货架数量超过画面行数，已忽略: " + str(row))
			break
		var shelf_data: Dictionary = Content.shelves[row]
		var shelf_id := str(shelf_data.get("id", ""))
		if not SaveData.is_shelf_unlocked(shelf_id):
			_slot_root.add_child(_make_locked_label(shelf_data, row))
			continue
		var entries := Content.items_of_shelf(shelf_data)
		for col in entries.size():
			var slot := ShelfSlot.new(entries[col], SLOT_SIZE)
			slot.position = Vector2(SLOT_LEFT + col * (SLOT_SIZE.x + SLOT_GAP), float(BOARD_TOPS[row]) + SLOT_TOP_OFFSET)
			_slot_root.add_child(slot)
			_slots.append({"node": slot, "item": entries[col], "row": row})
	if _slots.is_empty():
		return
	_focus_index = clampi(_focus_index, 0, _slots.size() - 1)
	for index in _slots.size():
		_slots[index]["node"].focused = index == _focus_index

## 后端局：货架上摆今天会点到的商品（同一单词只摆一个格子）。
func _build_plan_shelves() -> void:
	var products := _plan_products()
	for index in products.size():
		var row: int = index / ROW_CAPACITY
		if row >= BOARD_TOPS.size():
			push_warning("今日商品超过画面容量，已忽略多余部分")
			break
		var col: int = index % ROW_CAPACITY
		var slot := ShelfSlot.new(products[index], SLOT_SIZE)
		slot.position = Vector2(SLOT_LEFT + col * (SLOT_SIZE.x + SLOT_GAP), float(BOARD_TOPS[row]) + SLOT_TOP_OFFSET)
		_slot_root.add_child(slot)
		_slots.append({"node": slot, "item": products[index], "row": row})
	if _slots.is_empty():
		return
	_focus_index = clampi(_focus_index, 0, _slots.size() - 1)
	for index in _slots.size():
		_slots[index]["node"].focused = index == _focus_index

func _plan_products() -> Array:
	var out: Array = []
	var seen := {}
	for entry in session.plan:
		var id := str(entry.get("id", ""))
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		out.append(entry)
	return out

func _make_locked_label(shelf_data: Dictionary, row: int) -> Label:
	var need := int(shelf_data.get("unlock_after_orders", 0))
	var label := UiKit.label("Locked · %d orders to open" % need, 28, Color("9C8574"))
	label.position = Vector2(BOARD_LEFT + 20, float(BOARD_TOPS[row]) + 58)
	label.size = Vector2(624, 44)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label

func _update_hud() -> void:
	_stars_label.text = str(SaveData.stars)
	var target := session.orders_target if session != null else SaveData.effective_orders_per_day()
	var done := session.day_orders_done if session != null else 0
	var shown := mini(done + 1, target)
	var day := session.day_number if session != null else SaveData.day_index
	_info_label.text = "Day %d        Order %d / %d" % [day, shown, target]

func _move_focus(direction: String) -> void:
	if _slots.is_empty():
		return
	var by_row := {}
	for index in _slots.size():
		var row: int = _slots[index]["row"]
		if not by_row.has(row):
			by_row[row] = []
		by_row[row].append(index)
	var current_row: int = _slots[_focus_index]["row"]
	var row_list: Array = by_row[current_row]
	var pos := row_list.find(_focus_index)
	if direction == "left":
		pos = (pos - 1 + row_list.size()) % row_list.size()
		_set_focus(row_list[pos])
		Audio.play_sfx("sfx_click")
		return
	if direction == "right":
		pos = (pos + 1) % row_list.size()
		_set_focus(row_list[pos])
		Audio.play_sfx("sfx_click")
		return
	var rows: Array = by_row.keys()
	rows.sort()
	var row_pos := rows.find(current_row)
	var next_row_pos := row_pos - 1 if direction == "up" else row_pos + 1
	if next_row_pos < 0 or next_row_pos >= rows.size():
		return
	var target_list: Array = by_row[rows[next_row_pos]]
	_set_focus(target_list[mini(pos, target_list.size() - 1)])
	Audio.play_sfx("sfx_click")

func _set_focus(index: int) -> void:
	if index < 0 or index >= _slots.size():
		return
	for i in _slots.size():
		_slots[i]["node"].focused = i == index
	_focus_index = index

func _select_focused() -> void:
	if _slots.is_empty():
		return
	var entry: Dictionary = _slots[_focus_index]
	session.choose(entry["item"])

func _on_order_started(order: Dictionary) -> void:
	_current_order = order
	_busy = true
	_focus_enabled = false
	_clear_hints()
	_customer.set_mood("waiting")
	_bubble_icon.item_id = str(order.get("id", ""))
	_bubble_icon.texture = null
	_apply_bubble_image(order)
	_bubble_caption.text = "Customer says"
	_bubble_text.text = str(order.get("sentence", ""))
	_pop_bubble()
	_play_sentence(order)
	await get_tree().create_timer(LISTEN_DELAY).timeout
	if not is_inside_tree():
		return
	if _summary_layer != null or session.current.is_empty():
		return
	if str(order.get("id", "")).is_empty():
		# 纯问候顾客：没有商品要点，听完这句就算接待完成
		await get_tree().create_timer(0.9).timeout
		if not is_inside_tree() or _summary_layer != null or session.current.is_empty():
			return
		session.complete_greeting()
		return
	_busy = false
	_focus_enabled = true
	if not _slots.is_empty():
		_set_focus(randi() % _slots.size())
	_update_hud()

func _on_order_resolved(result: int, order: Dictionary, chosen: Dictionary) -> void:
	if result == ShopSession.Result.CORRECT:
		_on_correct(order, chosen)
	elif result == ShopSession.Result.WRONG:
		_on_wrong(order, chosen)
	elif result == ShopSession.Result.GREETED:
		_on_greeted(order)

func _on_correct(order: Dictionary, chosen: Dictionary) -> void:
	_busy = true
	_focus_enabled = false
	_clear_hints()
	_customer.set_mood("happy")
	_bubble_caption.text = "You did it!"
	_bubble_text.text = "Thank you!  Here you are, %s." % str(order.get("word", ""))
	_pop_bubble()
	_update_hud()
	_spawn_reward_fx(chosen)
	Audio.play_sfx("sfx_correct")
	await get_tree().create_timer(0.35).timeout
	if not is_inside_tree():
		return
	Audio.play_voice("fb_thankyou")
	await get_tree().create_timer(1.5).timeout
	if not is_inside_tree():
		return
	_customer.set_mood("idle")
	_bubble_text.text = "Next customer, please!"
	_bubble_icon.item_id = ""
	_bubble_icon.texture = null
	session.next_order()
	_update_hud()

func _on_greeted(order: Dictionary) -> void:
	_busy = true
	_focus_enabled = false
	_clear_hints()
	_customer.set_mood("happy")
	_bubble_caption.text = "Nice to meet you!"
	_bubble_text.text = str(order.get("sentence", ""))
	_pop_bubble()
	_update_hud()
	Audio.play_sfx("sfx_correct")
	await get_tree().create_timer(1.2).timeout
	if not is_inside_tree():
		return
	_customer.set_mood("idle")
	_bubble_icon.item_id = ""
	_bubble_icon.texture = null
	session.next_order()
	_update_hud()

func _on_wrong(order: Dictionary, chosen: Dictionary) -> void:
	Audio.play_sfx("sfx_wrong")
	_play_word(order)
	_bubble_caption.text = "Try again"
	_bubble_text.text = str(order.get("sentence", ""))
	_shake(_bubble)
	_wobble(_find_slot_node(str(chosen.get("id", ""))))
	_toast_message("Try again · listen and look")
	if session.hint_visible():
		_highlight_target(str(order.get("id", "")))

func _on_day_finished(summary: Dictionary) -> void:
	_busy = true
	_focus_enabled = false
	_show_summary(summary)
	await _report_day(summary)

func _on_shelf_unlocked(shelf_data: Dictionary) -> void:
	_pending_unlocks.append(shelf_data)
	Audio.play_sfx("sfx_unlock")

func _show_summary(summary: Dictionary) -> void:
	if _summary_layer != null:
		return
	var layer := Control.new()
	UiKit.fill(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.24, 0.16, 0.12, 0.45)
	UiKit.fill(dim)
	layer.add_child(dim)

	var panel := UiKit.panel(UiKit.PAPER, 34, UiKit.YELLOW, 8)
	panel.position = Vector2(320, 150)
	panel.size = Vector2(640, 420)
	layer.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(column)

	var title := UiKit.label("Great job!", 60, UiKit.COFFEE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var stats := UiKit.label("%d orders · +%d stars" % [int(summary.get("orders", 0)), int(summary.get("stars", 0))], 30, UiKit.DARK)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(stats)

	var total := UiKit.label("You have %d stars now" % SaveData.stars, 26, Color("8C6A55"))
	total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(total)

	var new_words: Array = summary.get("new_words", [])
	if not new_words.is_empty():
		var learned := UiKit.label("New words: %s" % ", ".join(new_words), 30, Color("3F9A6E"))
		learned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		learned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(learned)

	var new_phrases: Array = summary.get("new_phrases", [])
	if not new_phrases.is_empty():
		var phrase := UiKit.label("New phrase: %s" % str(new_phrases[0]), 28, Color("3F9A6E"))
		phrase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		phrase.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(phrase)

	for shelf_data in _pending_unlocks:
		var unlocked := UiKit.label("New shelf: %s!" % str(shelf_data.get("name", "")), 34, Color("3F9A6E"))
		unlocked.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(unlocked)

	_summary_hint = UiKit.label("OK: next day        Back: menu", 24, Color("8C6A55"))
	_summary_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_summary_hint)

	_summary_layer = layer
	add_child(layer)
	layer.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(layer, "modulate:a", 1.0, 0.25)
	Audio.play_voice("fb_greatjob")

func _set_summary_hint(text: String) -> void:
	if _summary_hint == null or not is_instance_valid(_summary_hint):
		return
	_summary_hint.text = text

## 结算上报：把每个顾客的成败发给后端，由后端推进复习间隔与游戏天。
func _report_day(summary: Dictionary) -> void:
	if not session.backend_mode() or not session.plan_needs_report or not Backend.enabled():
		_set_summary_hint("OK: next day        Back: menu")
		return
	_reporting = true
	_set_summary_hint("Saving today's words...")
	var result: Dictionary = await Backend.report_session(summary.get("results", []))
	if result.is_empty():
		_reporting = false
		_set_summary_hint("Save failed · OK to continue")
		return
	session.mark_reported(result)
	# 顺手把下一天的顾客取好，孩子按 OK 时就不用再等网络
	var data: Dictionary = await Backend.load_session()
	_reporting = false
	var items: Array = []
	if not bool(data.get("offline", false)):
		items = Backend.items_from_session(data)
	if not items.is_empty():
		_next_plan = {"items": items, "meta": Backend.session_meta(data)}
		_set_summary_hint("Day %d is ready        OK: next day" % int(session.plan_meta.get("game_day", 1)))
	else:
		_set_summary_hint("No new day online · OK to play again")

func _close_summary() -> void:
	if _summary_layer == null:
		return
	_summary_layer.queue_free()
	_summary_layer = null
	_summary_hint = null

func _start_next_day() -> void:
	if _reporting:
		_toast_message("Saving today's words...")
		return
	_close_summary()
	_pending_unlocks.clear()
	SaveData.record_day_done()
	if session.backend_mode():
		if _next_plan.is_empty():
			_toast_message("No new day online · let's play again")
		else:
			session.set_plan(_next_plan.get("items", []), _next_plan.get("meta", {}), true)
			_next_plan = {}
	_rebuild_shelves()
	session.start_day()
	_update_hud()

## 开局取今日局：已有未上报的局就继续用，否则向后端请求（失败则退回本地内容）。
func _ensure_day_plan() -> void:
	if session.backend_mode() and session.plan_needs_report:
		return
	if not Backend.enabled():
		session.clear_plan()
		return
	_toast_message("Loading today's customers...")
	var data: Dictionary = await Backend.load_session()
	if not is_inside_tree():
		return
	var items := Backend.items_from_session(data)
	if items.is_empty():
		session.clear_plan()
		_toast_message("No theme online · local menu")
		return
	var offline := bool(data.get("offline", false))
	session.set_plan(items, Backend.session_meta(data), not offline)
	if offline:
		_toast_message("Offline · last saved day")

func _on_speech_result(text: String) -> void:
	if _summary_layer != null or _busy or _current_order.is_empty():
		return
	_toast_message("I heard: " + text)
	if Speech.matches(text, _current_order.get("accepted", [])):
		var target := _slot_item(str(_current_order.get("id", "")))
		if not target.is_empty():
			session.choose(target)

func _on_voice_pressed() -> void:
	if _current_order.is_empty():
		return
	_play_word(_current_order)
	_toast_message("Listening..." if Speech.is_online() else "Listen again")

## 词序：后端局用接口给的商品图/读音，语音不可用时用本地音频兜底。
func _play_sentence(order: Dictionary) -> void:
	if not Audio.voice_enabled():
		return
	if session.backend_mode():
		var stream: AudioStream = await Media.sentence_audio(order)
		if not is_inside_tree():
			return
		if stream != null:
			Audio.play_stream(stream)
			return
	Audio.play_sentence(str(order.get("id", "")))

func _play_word(order: Dictionary) -> void:
	if not Audio.voice_enabled():
		return
	if session.backend_mode():
		var stream: AudioStream = await Media.audio(str(order.get("audio_url", "")))
		if stream != null:
			Audio.play_stream(stream)
			return
	Audio.play_word(str(order.get("id", "")))

func _apply_bubble_image(order: Dictionary) -> void:
	_bubble_token += 1
	var url := str(order.get("image_url", ""))
	if url.is_empty():
		return
	var token := _bubble_token
	var picture: Texture2D = await Media.image(url)
	if not is_inside_tree() or token != _bubble_token:
		return
	_bubble_icon.texture = picture

func _slot_item(item_id: String) -> Dictionary:
	for entry in _slots:
		var item: Dictionary = entry["item"]
		if str(item.get("id", "")) == item_id:
			return item
	return {}

func handle_action(action: String) -> void:
	if _summary_layer != null:
		if action == "confirm":
			Audio.play_sfx("sfx_click")
			_start_next_day()
		elif action == "cancel":
			Audio.play_sfx("sfx_click")
			GameFlow.goto("title")
		return
	if action == "cancel":
		Audio.play_sfx("sfx_click")
		GameFlow.goto("title")
		return
	if action == "voice":
		_on_voice_pressed()
		return
	if _busy or not _focus_enabled or _slots.is_empty():
		return
	match action:
		"left", "right", "up", "down":
			_move_focus(action)
		"confirm":
			Audio.play_sfx("sfx_click")
			_select_focused()

func _clear_hints() -> void:
	for entry in _slots:
		entry["node"].hint = false

func _highlight_target(item_id: String) -> void:
	var node := _find_slot_node(item_id)
	if node != null:
		node.hint = true
		_toast_message("Look here!")

func _find_slot_node(item_id: String) -> ShelfSlot:
	for entry in _slots:
		if str(entry["item"].get("id", "")) == item_id:
			return entry["node"]
	return null

func _spawn_reward_fx(chosen: Dictionary) -> void:
	var node := _find_slot_node(str(chosen.get("id", "")))
	var origin := Vector2(900, 300)
	if node != null:
		origin = node.position + node.size * 0.5 + Vector2(-20, -40)
	var label := UiKit.label("+1", 44, UiKit.PEACH)
	UiKit.outlined(label, 10, UiKit.WHITE)
	label.position = origin
	add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", origin + Vector2(0, -110), 1.1).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.5).set_delay(0.6)
	tween.chain().tween_callback(label.queue_free)

	for index in 4:
		var star := StarIcon.new(26)
		star.position = origin
		add_child(star)
		var angle := -PI * 0.5 + (float(index) - 1.5) * 0.5
		var target := origin + Vector2(cos(angle), sin(angle)) * 120.0
		var star_tween := create_tween()
		star_tween.set_parallel(true)
		star_tween.tween_property(star, "position", target, 0.7).set_ease(Tween.EASE_OUT)
		star_tween.tween_property(star, "modulate:a", 0.0, 0.7).set_delay(0.2)
		star_tween.chain().tween_callback(star.queue_free)

func _toast_message(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_interval(1.4)
	tween.tween_property(_toast, "modulate:a", 0.0, 0.5)

func _pop_bubble() -> void:
	_bubble.pivot_offset = _bubble.size * 0.5
	_bubble.scale = Vector2(0.88, 0.88)
	var tween := create_tween()
	tween.tween_property(_bubble, "scale", Vector2.ONE, 0.16).set_ease(Tween.EASE_OUT)

func _shake(node: Control) -> void:
	var base := node.position
	var tween := create_tween()
	for offset in [Vector2(8, 0), Vector2(-8, 0), Vector2(5, 0), Vector2(0, 0)]:
		tween.tween_property(node, "position", base + offset, 0.06)

func _wobble(node: Control) -> void:
	if node == null:
		return
	var base := node.rotation
	var tween := create_tween()
	for angle in [0.06, -0.06, 0.03, 0.0]:
		tween.tween_property(node, "rotation", base + angle, 0.07)
