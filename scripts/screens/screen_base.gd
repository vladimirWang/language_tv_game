class_name ScreenBase
extends Control
## 界面基类：只用统一动作驱动，不直接读按键，方便以后换成 Joy-Con / 语音 / 体感。

func setup(_payload: Dictionary) -> void:
	pass

func handle_action(_action: String) -> void:
	pass
