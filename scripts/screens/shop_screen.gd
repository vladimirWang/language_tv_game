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
const FLOOR_Y := 700.0
## 跟读：语音网关在线时请孩子复述一句，等这么久没识别到就当听不清、仍算通过。
const REPEAT_WINDOW := 4.0
const REPEAT_TARGET_SCORE := 0.5
## 问候顾客的期望回答：按句子功能编码匹配；等孩子开口的时长（秒）。
const GREETING_REPLIES := {"greet.how": "I'm fine, thank you."}
const REPLY_WINDOW := 5.0
## 没有语音网关时用设备麦克风录多久：一直等孩子说完，连续静音这么久算说完。
const SILENCE_LIMIT := 3.0
## 一直没开口时最多等这么久就放弃，避免卡住流程。
const NO_VOICE_LIMIT := 6.0
## 录音上限（防止一直有噪音导致不结束）。
const RECORD_MAX := 15.0
## 开局检测话筒时给语音网关的连接等待（秒）。
const MIC_CHECK_WAIT := 3.0
## 开业时长：进入经营界面即开始计时，家长日历按真实日期统计。
const PLAY_FLUSH_INTERVAL := 15.0
## 柜台前排队位置：0 号为正在接待的顾客（离柜台最近），越往后越小、越靠右。
const QUEUE_SLOTS := [
	{"center": 300.0, "height": 300.0},
	{"center": 520.0, "height": 252.0},
	{"center": 690.0, "height": 228.0},
	{"center": 830.0, "height": 206.0},
	{"center": 950.0, "height": 190.0},
]

var session: ShopSession

var _slot_root: Control
var _slots: Array = []
var _focus_index := 0
var _focus_enabled := false
var _busy := true

var _shopkeeper: CustomerView
var _queue_root: Control
var _queue: Array = []
var _bubble: PanelContainer
var _bubble_tail: Panel
var _bubble_portrait: CustomerView
var _bubble_text: Label
var _bubble_caption: Label
var _mic_badge: MicIcon
var _stars_label: Label
var _info_label: Label
var _toast: Label
var _summary_layer: Control
var _summary_hint: Label

var _current_order: Dictionary = {}
var _pending_unlocks: Array = []
var _reporting := false
var _next_plan: Dictionary = {}
var _awaiting_repeat := false
var _repeat_text := ""
var _awaiting_reply := false
var _reply_text := ""
## 期望回答：网关会连续推部分识别结果，用它挑最贴近的一条。
var _reply_target := ""
var _reply_updated := 0
## 顾客接待完向左离场的速度（像素/秒）：想让他们走快/走慢就改这里。
var walk_out_speed := 220.0
## 本次在经营界面待了多少秒（攒够一段时间再落盘）。
var _play_seconds := 0.0

## 在经营界面的每一帧都计时，家长日历据此显示使用时长。
func _process(delta: float) -> void:
	_play_seconds += delta
	if _play_seconds >= PLAY_FLUSH_INTERVAL:
		SaveData.log_play_seconds(_play_seconds)
		_play_seconds = 0.0

func _exit_tree() -> void:
	if _play_seconds > 0.0:
		SaveData.log_play_seconds(_play_seconds)
		_play_seconds = 0.0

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
	# 上次没上报成功的结算，能连上后端就先补报
	await Backend.flush_pending_report()
	if not is_inside_tree():
		return
	await _ensure_day_plan()
	if not is_inside_tree():
		return
	await _play_theme_intro_if_needed()
	if not is_inside_tree():
		return
	_rebuild_shelves()
	_build_queue()
	_update_hud()
	await _check_microphone()
	if not is_inside_tree():
		return
	session.start_day()
	# 后端局的天数/顾客数要等 start_day 之后才确定，这里补一次刷新。
	_update_hud()

func _build() -> void:
	add_child(ShopBackdrop.new())

	# 店主站在柜台后（先画，后画的柜台会挡住他的下半身）
	_shopkeeper = CustomerView.new(0)
	_shopkeeper.shopkeeper = true
	_shopkeeper.size = Vector2(173, 260)
	_shopkeeper.position = Vector2(114, 300)
	add_child(_shopkeeper)
	add_child(CounterView.new())

	_queue_root = Control.new()
	UiKit.fill(_queue_root)
	_queue_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_queue_root)

	_slot_root = Control.new()
	UiKit.fill(_slot_root)
	_slot_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slot_root)

	_build_bubble()
	_build_hud()

	# 轮到孩子开口时出现的麦克风遮罩（默认隐藏，尺寸为视口的 1/3 × 1/3，贴底部居中）
	_mic_badge = MicIcon.new()
	var view := get_viewport_rect().size
	_mic_badge.size = Vector2(view.x / 3.0, view.y / 3.0)
	_mic_badge.position = Vector2((view.x - _mic_badge.size.x) * 0.5, view.y - _mic_badge.size.y)
	add_child(_mic_badge)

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

	_bubble_portrait = CustomerView.new(0)
	_bubble_portrait.portrait = true
	_bubble_portrait.custom_minimum_size = Vector2(116, 116)
	row.add_child(_bubble_portrait)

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

## 今天要接待的顾客（数量与今日订单数一致），按 variant 换不同形象。
func _build_queue() -> void:
	for entry in _queue:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_queue.clear()
	if _queue_root == null:
		return
	var count: int = session.day_customer_count() if session != null else 0
	for index in count:
		var view := CustomerView.new(index)
		_queue_root.add_child(view)
		_queue.append({"node": view})
	_layout_queue(false)

## 按排队位置摆放：0 号在柜台前，后面的依次向右、略小。
func _layout_queue(animate: bool = true) -> void:
	for index in _queue.size():
		var slot: Dictionary = QUEUE_SLOTS[mini(index, QUEUE_SLOTS.size() - 1)]
		var height := float(slot["height"])
		var target_size := Vector2(height * 2.0 / 3.0, height)
		var target_pos := Vector2(float(slot["center"]) - target_size.x * 0.5, FLOOR_Y - height)
		var node: CustomerView = _queue[index]["node"]
		if not is_instance_valid(node):
			continue
		if not animate:
			node.size = target_size
			node.position = target_pos
			continue
		var tween := create_tween()
		tween.set_parallel(true)
		tween.tween_property(node, "position", target_pos, 0.28)
		tween.tween_property(node, "size", target_size, 0.28)

func _current_customer() -> CustomerView:
	if _queue.is_empty():
		return null
	var node: CustomerView = _queue[0]["node"]
	return node if is_instance_valid(node) else null

## 接待完的顾客向左走出画面，后面的顾客往前补位；离场速度见 walk_out_speed。
func _customer_walks_out() -> void:
	var node := _current_customer()
	if node == null:
		_queue.clear()
		return
	node.set_mood("walking")
	var exit_x := -node.size.x - 60.0
	var distance := maxf(node.position.x - exit_x, 1.0)
	var duration := clampf(distance / maxf(walk_out_speed, 10.0), 0.2, 8.0)
	var tween := create_tween()
	tween.tween_property(node, "position:x", exit_x, duration).set_ease(Tween.EASE_IN)
	await tween.finished
	if not is_inside_tree():
		return
	if is_instance_valid(node):
		node.queue_free()
	_queue.pop_front()
	_layout_queue(true)

func _set_shopkeeper_mood(value: String) -> void:
	if _shopkeeper != null:
		_shopkeeper.set_mood(value)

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
	_set_shopkeeper_mood("idle")
	var customer := _current_customer()
	if customer != null:
		customer.set_mood("waiting")
		# 气泡左侧显示正在说话的这位顾客
		_bubble_portrait.set_variant(customer.variant)
		_bubble_portrait.set_mood("idle")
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
		# 纯问候顾客：语音网关在线时请孩子用话筒回答，答错就播正确说法
		await _answer_greeting(order)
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
	var customer := _current_customer()
	if customer != null:
		customer.set_mood("happy")
	_set_shopkeeper_mood("happy")
	_bubble_caption.text = "You did it!"
	_bubble_text.text = "Thank you!  Here you are, %s." % str(order.get("word", ""))
	_pop_bubble()
	_update_hud()
	# 只有第一次就对才飘 +1；试错拿到的不给星，也不再显示奖励特效
	if session.last_reward > 0:
		_spawn_reward_fx(chosen)
	Audio.play_sfx("sfx_correct")
	await get_tree().create_timer(0.35).timeout
	if not is_inside_tree():
		return
	Audio.play_voice("fb_thankyou")
	await get_tree().create_timer(1.5).timeout
	if not is_inside_tree():
		return
	await _repeat_sentence(order)
	if not is_inside_tree():
		return
	_set_shopkeeper_mood("idle")
	_bubble_text.text = "Next customer, please!"
	await _customer_walks_out()
	if not is_inside_tree():
		return
	session.next_order()
	_update_hud()

func _on_greeted(order: Dictionary) -> void:
	_busy = true
	_focus_enabled = false
	_clear_hints()
	var customer := _current_customer()
	if customer != null:
		customer.set_mood("happy")
	_bubble_caption.text = "Nice to meet you!"
	_bubble_text.text = str(order.get("sentence", ""))
	_pop_bubble()
	_update_hud()
	Audio.play_sfx("sfx_correct")
	await get_tree().create_timer(1.2).timeout
	if not is_inside_tree():
		return
	await _customer_walks_out()
	if not is_inside_tree():
		return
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
	# 家长日历：记下这一天真正得到的星（最高/最低由存档侧统计）
	SaveData.log_day_stars(int(summary.get("stars", 0)))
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

	# 当天得到的星：有几颗就画几颗实体星星
	var gained_count := int(summary.get("stars", 0))
	var star_row := HBoxContainer.new()
	star_row.alignment = BoxContainer.ALIGNMENT_CENTER
	star_row.add_theme_constant_override("separation", 6)
	column.add_child(star_row)
	var star_size := 72 if gained_count <= 5 else 54
	for index in maxi(gained_count, 1):
		var gained_star := StarIcon.new(star_size)
		gained_star.custom_minimum_size = Vector2(star_size, star_size)
		star_row.add_child(gained_star)
	if gained_count <= 0:
		# 一颗没得也别空着：给个灰星，孩子知道今天没拿到
		(star_row.get_child(0) as StarIcon).color = Color("D9C7B4")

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
		print("[SHOP] 结算上报失败: %s" % Backend.last_error)
		# 已暂存本地就说明只是网络问题，下次开局会自动补报；否则不谎报已保存
		if Backend.has_pending_report():
			_set_summary_hint("Saved on this TV · will sync later")
		else:
			_set_summary_hint("OK: next day")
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
	# 下一天可能已经切到新主题，这时补播一次标题动画。
	await _play_theme_intro_if_needed()
	if not is_inside_tree():
		return
	_rebuild_shelves()
	_build_queue()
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

## 纯问候顾客：请孩子用话筒回答，ASR + 后端模型判定是否答对；
## 答错（或没开口）就展示并朗读正确说法，再算接待完成。
## 收音优先用设备麦克风（连续静音 3 秒算说完，不设 5 秒上限），没麦克风再退到语音网关。
func _answer_greeting(order: Dictionary) -> void:
	var reply := _expected_reply(order)
	if reply.is_empty():
		await _finish_greeting_without_mic("")
		return
	# 等顾客那句真正读完（含 TTS 拉取时间）再亮遮罩开口，避免录到喇叭里的回声
	var guard := 0.0
	while guard < 8.0 and Audio.voice_busy():
		await get_tree().create_timer(0.1).timeout
		guard += 0.1
	if not is_inside_tree():
		return
	# 亮话筒遮罩 + 切到「轮到你」提示，同时立刻开始录音
	_show_listening_prompt()
	_set_mic_badge(true)
	var spoken := ""
	var gateway := Speech.is_online()
	var mic_started := false
	if not gateway and Backend.enabled():
		mic_started = await Mic.begin()
	_log_mic("greeting sentence=\"%s\" reply=\"%s\" gateway=%s mic=%s device=\"%s\"" % [
		str(order.get("sentence", "")), reply, gateway, mic_started, AudioServer.input_device])
	if gateway:
		# 树莓派上的话筒：识别结果由语音网关推回来
		spoken = await _listen_for_reply(REPLY_WINDOW, reply)
		_set_mic_badge(false)
		_log_mic("  gateway heard=\"%s\"" % spoken)
	elif mic_started:
		var wav := await _record_until_silence()
		_set_mic_badge(false)
		if not is_inside_tree():
			return
		if not wav.is_empty():
			_toast_message("Checking your answer...")
			spoken = await Backend.transcribe_wav(wav)
		_log_mic("  peak=%.3f voice=%s bytes=%d heard=\"%s\"" % [Mic.peak_max, Mic.has_voice(), wav.size(), spoken])
		if spoken.is_empty():
			# 自己看到听到没听到：告诉孩子这次没收进声音（电视上最常见是没戴话筒）
			_toast_message("I didn't catch that · say it again" if Mic.has_voice() else "I didn't hear you")
	else:
		# 完全收不到声音：先提醒戴话筒，再把正确说法读一遍
		_set_mic_badge(false)
		await _prompt_microphone()
		await _finish_greeting_without_mic(reply)
		return
	print("[SHOP] greeting \"%s\" gateway=%s mic=%s peak=%.3f heard=\"%s\" reply=\"%s\"" % [
		str(order.get("sentence", "")), gateway, mic_started, Mic.peak_max, spoken, reply])
	if not is_inside_tree() or _summary_layer != null or session.current.is_empty():
		return
	var ok := false
	if not spoken.is_empty():
		ok = Speech.sentence_score(spoken, reply) >= REPEAT_TARGET_SCORE
		if not ok:
			# 词面对不上时交给后端模型按语义再判一次（口音、简略回答都能过）
			var judged: Dictionary = await Backend.check_reply(str(order.get("sentence", "")), reply, spoken)
			if not is_inside_tree():
				return
			ok = not judged.is_empty() and bool(judged.get("ok", false))
	if ok:
		_set_shopkeeper_mood("happy")
		_bubble_caption.text = "Nice!"
		_bubble_text.text = "Great answer!"
		_pop_bubble()
		Audio.play_sfx("sfx_correct")
	else:
		# 答错不惩罚：把正确说法显示出来并读一遍，孩子听过再走
		_show_correct_answer(reply)
		await _speak_text(reply)
		if not is_inside_tree():
			return
		await get_tree().create_timer(1.2).timeout
		if not is_inside_tree() or _summary_layer != null or session.current.is_empty():
			return
	session.complete_greeting(ok)
	if not ok:
		session.set_last_sentence_ok(false)

## 开局检测话筒：电视上的话筒接在树莓派，只有语音网关在线才算连上；电脑看设备输入。
func _check_microphone() -> void:
	var waited := 0.0
	while waited < MIC_CHECK_WAIT and not Speech.is_online():
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
		if not is_inside_tree():
			return
	var ready := Speech.is_online() or (not is_tv_device() and Mic.has_device())
	_log_mic("mic check ok=%s gateway=%s device=%s" % [ready, Speech.is_online(), Mic.has_device()])
	if ready:
		return
	_toast_message("Microphone not connected · check the gateway")
	_bubble_caption.text = "Microphone"
	_bubble_text.text = "Please connect the microphone, then talk to customers."
	_pop_bubble()

## 提示轮到孩子说话，并在 HUD 上显示正在听。
func _show_listening_prompt() -> void:
	_bubble_caption.text = "Your turn!"
	_bubble_text.text = "Answer the customer."
	_pop_bubble()
	_toast_message("Listening...")

## 电视上没有终端可看，把话筒作答的关键数据追加到 user://mic_log.txt，家长/开发排查用。
func _log_mic(line: String) -> void:
	var file := FileAccess.open("user://mic_log.txt", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("user://mic_log.txt", FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("%s %s" % [Time.get_datetime_string_from_system(), line])
	file.close()

## 显示/隐藏话筒遮罩，让孩子知道该对着麦克风说话。
func _set_mic_badge(visible_now: bool) -> void:
	if _mic_badge != null:
		_mic_badge.visible = visible_now

## 录音直到孩子说完：连续静音 3 秒结束；一直没开口则等到上限。
## 只要录到过一点声音就交出去转写，避免音量偏小被判成"没说话"。
func _record_until_silence() -> PackedByteArray:
	var announced := false
	while is_inside_tree() and Mic.recording:
		if not announced and Mic.has_voice():
			announced = true
			_toast_message("I hear you...")
		if Mic.has_voice() and Mic.silence_seconds() >= SILENCE_LIMIT:
			break
		if not Mic.has_voice() and Mic.elapsed_seconds() >= NO_VOICE_LIMIT:
			break
		if Mic.elapsed_seconds() >= RECORD_MAX:
			break
		await get_tree().create_timer(0.1).timeout
	print("[SHOP] record elapsed=%.1f voice=%s peak=%.3f busy=%s" % [
		Mic.elapsed_seconds(), Mic.has_voice(), Mic.peak_max, Audio.voice_busy()])
	return Mic.end()

func _show_correct_answer(reply: String) -> void:
	_bubble_caption.text = "Say:"
	_bubble_text.text = reply
	_pop_bubble()

## 没有可用麦克风时提醒佩戴话筒（电视）或检查麦克风（电脑）。
func _prompt_microphone() -> void:
	_bubble_caption.text = "Microphone"
	_bubble_text.text = "Please wear the microphone." if is_tv_device() else "Microphone not found."
	_pop_bubble()
	_toast_message("Wear the microphone to answer" if is_tv_device() else "No microphone · listen and repeat")
	await get_tree().create_timer(1.8).timeout

## 无法收音时：展示并朗读正确说法，听过再送客。
func _finish_greeting_without_mic(reply: String) -> void:
	_show_correct_answer(reply if not reply.is_empty() else "Hello!")
	await _speak_text(_bubble_text.text)
	if not is_inside_tree():
		return
	await get_tree().create_timer(1.2).timeout
	if not is_inside_tree() or _summary_layer != null or session.current.is_empty():
		return
	session.complete_greeting(false)

## 是否运行在电视上（Android TV），用于提示佩戴话筒。
func is_tv_device() -> bool:
	return OS.get_name() == "Android"

## 问候顾客的期望回答：按句子功能编码取；认不出就不考口语。
func _expected_reply(order: Dictionary) -> String:
	var code := str(order.get("function_code", ""))
	if GREETING_REPLIES.has(code):
		return str(GREETING_REPLIES[code])
	if str(order.get("sentence", "")).to_lower().begins_with("how are you"):
		return "I'm fine, thank you."
	return ""

## 等孩子开口回答问题，返回识别到的文本；超时返回空串。
## 等网关推识别结果：网关会连推多段部分结果，取最贴近期望回答的那条；
## 说得够好就立刻收尾，说完了但对不上也提前结束，别让孩子干等。
func _listen_for_reply(window: float, expected: String) -> String:
	_reply_text = ""
	_reply_target = expected
	_reply_updated = Time.get_ticks_msec()
	_awaiting_reply = true
	var waited := 0.0
	while waited < window:
		await get_tree().create_timer(0.1).timeout
		if not is_inside_tree():
			break
		waited += 0.1
		if _reply_text.is_empty():
			continue
		if Speech.sentence_score(_reply_text, expected) >= REPEAT_TARGET_SCORE:
			break
		if Time.get_ticks_msec() - _reply_updated >= 1500:
			break
	_awaiting_reply = false
	return _reply_text

## 用 TTS 读一段文本（播报正确回答）。
func _speak_text(text: String) -> void:
	if not Audio.voice_enabled() or text.is_empty():
		return
	var stream: AudioStream = await Media.sentence_audio({"sentence": text, "sentence_audio_url": ""})
	if not is_inside_tree():
		return
	if stream != null:
		Audio.play_stream(stream)

func _on_speech_result(text: String) -> void:
	if _awaiting_reply:
		# 部分结果会一段段变长，保留最接近目标回答的那条
		if Speech.sentence_score(text, _reply_target) >= Speech.sentence_score(_reply_text, _reply_target):
			_reply_text = text
			_reply_updated = Time.get_ticks_msec()
		return
	if _awaiting_repeat:
		_repeat_text = text
		return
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

## 跟读判定：只有语音网关在线时才请孩子复述；没识别到（听不清/害羞）仍记句子成功。
func _repeat_sentence(order: Dictionary) -> void:
	if not Speech.is_online():
		return
	var sentence := str(order.get("sentence", "")).strip_edges()
	if sentence.is_empty():
		return
	_bubble_caption.text = "Say it with me"
	_bubble_text.text = sentence
	_pop_bubble()
	_play_sentence(order)
	_repeat_text = ""
	_awaiting_repeat = true
	var waited := 0.0
	while waited < REPEAT_WINDOW and _repeat_text.is_empty():
		await get_tree().create_timer(0.1).timeout
		if not is_inside_tree():
			_awaiting_repeat = false
			return
		waited += 0.1
	_awaiting_repeat = false
	if _repeat_text.is_empty():
		return
	var ok := Speech.sentence_score(_repeat_text, sentence) >= REPEAT_TARGET_SCORE
	if session != null:
		session.set_last_sentence_ok(ok)
	_bubble_caption.text = "Perfect!" if ok else "Good try!"
	if ok:
		Audio.play_sfx("sfx_correct")
	else:
		_toast_message("Nice try · listen once more")

## 周主题切换：主题编码变了才播标题动画，同一个主题每天开局不重复播。
func _play_theme_intro_if_needed() -> void:
	if session == null:
		return
	var code := str(session.plan_meta.get("theme_code", ""))
	if code.is_empty():
		return
	var seen := str(SaveData.settings.get("last_theme_code", ""))
	if seen == code:
		return
	SaveData.set_setting("last_theme_code", code)
	var title := UiKit.ascii_or(str(session.plan_meta.get("theme_title", "")), code)
	var layer := Control.new()
	UiKit.fill(layer)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)

	var background := ColorRect.new()
	background.color = Color("FFF4E2")
	UiKit.fill(background)
	layer.add_child(background)

	var kicker := UiKit.label("New theme", 30, Color("A98563"))
	kicker.position = Vector2(0, 244)
	kicker.size = Vector2(1280, 40)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(kicker)

	var heading := UiKit.label(title, 66, UiKit.COFFEE)
	heading.position = Vector2(140, 296)
	heading.size = Vector2(1000, 96)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(heading)

	var caption := UiKit.label("Let's play and learn together!", 28, UiKit.DARK)
	caption.position = Vector2(0, 404)
	caption.size = Vector2(1280, 40)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(caption)

	Audio.play_sfx("sfx_unlock")
	layer.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(layer, "modulate:a", 1.0, 0.35)
	tween.tween_interval(1.3)
	tween.tween_property(layer, "modulate:a", 0.0, 0.4)
	await tween.finished
	if is_instance_valid(layer):
		layer.queue_free()

## 词序：后端局用接口给的商品图/读音，语音不可用时用本地音频兜底。
func _play_sentence(order: Dictionary) -> void:
	if not Audio.voice_enabled():
		return
	Audio.begin_pending()
	var stream: AudioStream = null
	if session.backend_mode():
		stream = await Media.sentence_audio(order)
	Audio.end_pending()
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
