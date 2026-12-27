extends Node
## 场景流转：负责界面切换与把输入动作转发给当前界面。只认统一动作，不关心输入来自什么设备。

signal screen_changed(screen_name: String)

const SCREENS := {
	"title": preload("res://scripts/screens/title_screen.gd"),
	"shop": preload("res://scripts/screens/shop_screen.gd"),
	"parent": preload("res://scripts/screens/parent_screen.gd"),
}

var current_name := ""
var current_screen: Control = null
var session: ShopSession = null

var _layer: Control = null
var _connected := false

func register_root(layer: Control) -> void:
	_layer = layer
	if not _connected:
		InputRouter.action_pressed.connect(_on_action)
		_connected = true

func goto(screen_name: String, payload: Dictionary = {}) -> void:
	if not SCREENS.has(screen_name):
		push_error("未知界面: " + screen_name)
		return
	if current_screen != null:
		if _layer != null and current_screen.get_parent() == _layer:
			_layer.remove_child(current_screen)
		current_screen.queue_free()
		current_screen = null
	var script: GDScript = SCREENS[screen_name]
	var screen := script.new() as Control
	screen.name = screen_name.capitalize()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(screen)
	current_screen = screen
	current_name = screen_name
	if screen.has_method("setup"):
		screen.call("setup", payload)
	screen_changed.emit(screen_name)

func start_session(seed_value: int = 0) -> ShopSession:
	session = ShopSession.new(seed_value)
	return session

func _on_action(action: String) -> void:
	if current_screen == null:
		return
	if current_screen.has_method("handle_action"):
		current_screen.call("handle_action", action)
