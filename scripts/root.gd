extends Node
## 场景根节点：挂载界面层、注册输入、处理 --selftest / --shot 调试参数。

const SELF_TEST := preload("res://scripts/tools/self_test.gd")

var _layer: Control

func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("FFF1DC")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	_layer = Control.new()
	_layer.name = "Screens"
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	GameFlow.register_root(_layer)

	var args := OS.get_cmdline_user_args()
	if args.has("--selftest"):
		await _run_self_test()
		return
	if args.has("--mic-probe"):
		await _run_mic_probe()
		return
	GameFlow.goto("title")
	if args.has("--demo"):
		await _run_demo()
		return
	var shot := ""
	for arg in args:
		if arg.begins_with("--shot="):
			shot = arg.substr(7)
	if not shot.is_empty():
		await _capture(shot)

func _run_self_test() -> void:
	var ok: bool = await SELF_TEST.run()
	print("[SELFTEST] RESULT: %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

## 调试：验证麦克风录音与静音判定（不进入游戏），用 -- --mic-probe 运行。
func _run_mic_probe() -> void:
	print("[MIC] inputs=%s current=%s enable_input=%s" % [AudioServer.get_input_device_list(), AudioServer.input_device, ProjectSettings.get_setting("audio/driver/enable_input")])
	if not await Mic.begin():
		print("[MIC] begin failed")
		get_tree().quit(1)
		return
	print("[MIC] recording")
	var tick := 0
	while Mic.elapsed_seconds() < 12.0:
		await get_tree().create_timer(0.2).timeout
		tick += 1
		if tick % 5 == 0:
			print("[MIC] t=%.1f peak=%.3f voice=%s" % [Mic.elapsed_seconds(), Mic.last_peak, Mic.has_voice()])
		if Mic.has_voice() and Mic.silence_seconds() >= 3.0:
			break
		if not Mic.has_voice() and Mic.elapsed_seconds() >= 6.0:
			break
	var elapsed := Mic.elapsed_seconds()
	var vox := Mic.has_voice()
	var wav := Mic.end()
	print("[MIC] voice=%s elapsed=%.1fs wav=%d bytes" % [vox, elapsed, wav.size()])
	if not wav.is_empty():
		var text: String = await Backend.transcribe_wav(wav)
		print("[MIC] transcript=\"%s\"" % text)
	get_tree().quit(0)

func _capture(target: String) -> void:
	if target == "shop" or target == "day":
		GameFlow.goto("shop")
	elif target == "parent":
		GameFlow.goto("parent")
	elif target == "parent_menu":
		GameFlow.goto("parent")
		await get_tree().create_timer(0.2).timeout
		GameFlow.current_screen.call("_build_menu")
	elif target == "calendar":
		GameFlow.goto("parent")
		await get_tree().create_timer(0.3).timeout
		GameFlow.current_screen.call("_build_menu")
		await get_tree().create_timer(0.2).timeout
		GameFlow.current_screen.call("_open_calendar")
	elif target == "summary":
		# 调试：直接弹出当日结算，方便检查版式
		GameFlow.goto("shop")
		await get_tree().create_timer(1.5).timeout
		if GameFlow.current_screen != null:
			GameFlow.current_screen.call("_show_summary", {
				"orders": 5, "stars": 3,
				"new_words": ["mouth"], "new_phrases": [], "results": [],
			})
		await get_tree().create_timer(0.8).timeout
	await get_tree().create_timer(2.5).timeout
	await _save_shot(target)
	get_tree().quit(0)

func _run_demo() -> void:
	GameFlow.goto("shop")
	await get_tree().create_timer(2.2).timeout
	await _save_shot("shop_idle")
	for attempt in 10:
		var screen := GameFlow.current_screen
		if screen == null:
			break
		var session: ShopSession = screen.get("session")
		if session == null or session.finished:
			break
		# 先等这一位顾客就位（上一位的离场动画期间 current 是空的）
		var arrived := 0.0
		while session.current.is_empty() and arrived < 15.0:
			await get_tree().create_timer(0.2).timeout
			arrived += 0.2
		if session.current.is_empty():
			break
		var target_id := str(session.current.get("id", ""))
		var before := session.day_orders_done
		if target_id.is_empty():
			# 纯问候顾客：等话筒流程自己走完（不按键）
			await get_tree().create_timer(2.5).timeout
			await _save_shot("shop_greeting")
			await _wait_orders(session, before, 30.0)
			continue
		var slots: Array = screen.get("_slots")
		for index in slots.size():
			if str(slots[index]["item"].get("id", "")) == target_id:
				screen.call("_set_focus", index)
		screen.call("handle_action", "confirm")
		await get_tree().create_timer(0.7).timeout
		if attempt == 0:
			await _save_shot("shop_correct")
		await _wait_orders(session, before, 30.0)
	await get_tree().create_timer(1.0).timeout
	await _save_shot("day_summary")
	get_tree().quit(0)

## 等这一位顾客接待完（已接待数 +1 或当天结束），用于 demo 自动推进。
func _wait_orders(session: ShopSession, before: int, limit: float) -> void:
	var waited := 0.0
	while waited < limit and is_inside_tree():
		if session.finished or session.day_orders_done > before:
			return
		await get_tree().create_timer(0.2).timeout
		waited += 0.2

func _save_shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "user://shot_%s.png" % shot_name
	var err := image.save_png(path)
	if err == OK:
		print("[SHOT] %s" % ProjectSettings.globalize_path(path))
	else:
		push_error("截图失败: %s" % str(err))
