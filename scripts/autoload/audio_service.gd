extends Node
## 音频层：语音与音效。语音文件由 tools/gen_audio.py 本地生成，缺文件时静默降级，不阻塞游戏。
## voice 开关只影响人声；界面音效不受影响。

const AUDIO_DIR := "res://assets/audio"

var _cache: Dictionary = {}
var _missing: Dictionary = {}
var _voice_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer

func _ready() -> void:
	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "VoicePlayer"
	_voice_player.volume_db = -1.0
	add_child(_voice_player)
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "SfxPlayer"
	_sfx_player.volume_db = -8.0
	add_child(_sfx_player)

func voice_enabled() -> bool:
	return bool(SaveData.settings.get("voice", true))

func play_sentence(item_id: String) -> void:
	_play("q_" + item_id, true)

func play_word(item_id: String) -> void:
	_play("w_" + item_id, true)

func play_voice(key: String) -> void:
	_play(key, true)

func play_sfx(key: String) -> void:
	_play(key, false)

## 播放后端拉取下来的语音（词条读音 / 句子朗读）。
func play_stream(stream: AudioStream) -> void:
	if stream == null or not voice_enabled():
		return
	_voice_player.stream = stream
	_voice_player.play()

func stop_voice() -> void:
	if _voice_player != null:
		_voice_player.stop()

func _play(key: String, is_voice: bool) -> void:
	if is_voice and not voice_enabled():
		return
	var stream := _stream(key)
	if stream == null:
		return
	if is_voice:
		_voice_player.stream = stream
		_voice_player.play()
	else:
		_sfx_player.stream = stream
		_sfx_player.play()

func _stream(key: String) -> AudioStream:
	if _cache.has(key):
		return _cache[key]
	var path := "%s/%s.wav" % [AUDIO_DIR, key]
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	if stream == null and not _missing.has(key):
		_missing[key] = true
		push_warning("音频缺失，已跳过: " + path)
	_cache[key] = stream
	return stream
