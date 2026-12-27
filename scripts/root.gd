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

func _capture(target: String) -> void:
	if target == "shop" or target == "day":
		GameFlow.goto("shop")
	elif target == "parent":
		GameFlow.goto("parent")
	elif target == "parent_menu":
		GameFlow.goto("parent")
		await get_tree().create_timer(0.2).timeout
		GameFlow.current_screen.call("_build_menu")
	await get_tree().create_timer(2.5).timeout
	await _save_shot(target)
	get_tree().quit(0)

func _run_demo() -> void:
	GameFlow.goto("shop")
	await get_tree().create_timer(2.2).timeout
	await _save_shot("shop_idle")
	for attempt in 5:
		var screen := GameFlow.current_screen
		if screen == null:
			break
		var session: ShopSession = screen.get("session")
		if session == null or session.current.is_empty():
			break
		var target_id := str(session.current.get("id", ""))
		var slots: Array = screen.get("_slots")
		for index in slots.size():
			if str(slots[index]["item"].get("id", "")) == target_id:
				screen.call("_set_focus", index)
		screen.call("handle_action", "confirm")
		await get_tree().create_timer(0.7).timeout
		if attempt == 0:
			await _save_shot("shop_correct")
		await get_tree().create_timer(3.1).timeout
	await get_tree().create_timer(1.0).timeout
	await _save_shot("day_summary")
	get_tree().quit(0)

func _save_shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "user://shot_%s.png" % shot_name
	var err := image.save_png(path)
	if err == OK:
		print("[SHOT] %s" % ProjectSettings.globalize_path(path))
	else:
		push_error("截图失败: %s" % str(err))
