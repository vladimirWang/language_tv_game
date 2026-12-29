extends Node
## 麦克风录音：用 AudioStreamMicrophone 把声音灌进独立总线，AudioEffectCapture 边录边测音量，
## 连续静音 3 秒视为说完。录到的声音转成 WAV 交后端转写，不依赖树莓派语音网关。

## 说话判定阈值（峰值振幅，0~1）：常见麦克风/电视外接话筒音量偏小，阈值取低一些。
const SILENCE_AMPLITUDE := 0.008
## 只要录到这么大的声音就送去转写，判定交给 ASR / 后端模型。
const AUDIO_FLOOR := 0.003
## 安卓等录音权限的时长（秒）。
const PERMISSION_WAIT := 6.0
## 环形缓冲长度：够一次长回答，避免抖动时丢帧。
const CAPTURE_SECONDS := 15.0
## 采集总线名：音量压到最低，避免把麦克风声音放出来啸叫。
const BUS_NAME := "MicCapture"

var recording := false
## 最近一次读到的峰值振幅，调试与界面动画可用。
var last_peak := 0.0
## 本次录音里读到过的最大峰值：判断"到底有没有开口"，也用于上传前补音量。
var peak_max := 0.0

var _effect: AudioEffectCapture
var _player: AudioStreamPlayer
var _frames: PackedVector2Array
var _voice_seen := false
var _last_voice_msec := 0
var _start_msec := 0
var _mix_rate := 44100

func _ready() -> void:
	_mix_rate = int(AudioServer.get_mix_rate())
	var bus := AudioServer.get_bus_index(BUS_NAME)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, BUS_NAME)
		# 总线音量拉到最低：采集效果在音量之前处理，录得到声音但不会放出来
		AudioServer.set_bus_volume_db(bus, -80.0)
	_effect = AudioEffectCapture.new()
	_effect.buffer_length = CAPTURE_SECONDS
	AudioServer.add_bus_effect(bus, _effect)
	# 麦克风必须作为播放流进入总线，采集效果才拿得到数据。
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = BUS_NAME
	add_child(_player)

func _process(_delta: float) -> void:
	if not recording or _effect == null:
		return
	var available := _effect.get_frames_available()
	if available <= 0:
		return
	var chunk := _effect.get_buffer(available)
	_frames.append_array(chunk)
	last_peak = _peak(chunk)
	peak_max = maxf(peak_max, last_peak)
	if last_peak >= SILENCE_AMPLITUDE:
		_voice_seen = true
		_last_voice_msec = Time.get_ticks_msec()

## 系统是否有输入设备（不检查录音权限），开局检测话筒用。
func has_device() -> bool:
	return not AudioServer.get_input_device_list().is_empty()

## 系统是否有可用麦克风（安卓还要确认录音权限已授予）。
func has_input() -> bool:
	if OS.get_name() == "Android":
		if not OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
			return false
	return not AudioServer.get_input_device_list().is_empty()

## 申请权限并开始录音；拿不到麦克风返回 false。
func begin() -> bool:
	if recording or _effect == null:
		return false
	if not await _ensure_permission():
		return false
	if not has_input():
		return false
	_effect.clear_buffer()
	_frames = PackedVector2Array()
	_voice_seen = false
	last_peak = 0.0
	peak_max = 0.0
	_start_msec = Time.get_ticks_msec()
	_last_voice_msec = _start_msec
	_player.play()
	recording = true
	return true

## 录音开始后是否听到过声音。
func has_voice() -> bool:
	return _voice_seen

## 已连续静音多少秒（还没开口时按录音时长算）。
func silence_seconds() -> float:
	if not recording:
		return 0.0
	return float(Time.get_ticks_msec() - _last_voice_msec) / 1000.0

## 已录了多久（秒）。
func elapsed_seconds() -> float:
	if not recording:
		return 0.0
	return float(Time.get_ticks_msec() - _start_msec) / 1000.0

## 结束录音并返回 WAV 字节；一点声音都没录到返回空。
func end() -> PackedByteArray:
	if not recording:
		return PackedByteArray()
	recording = false
	_player.stop()
	if _effect != null:
		var available := _effect.get_frames_available()
		if available > 0:
			_frames.append_array(_effect.get_buffer(available))
		_effect.clear_buffer()
		peak_max = maxf(peak_max, _peak(_frames))
	if _frames.is_empty() or (not _voice_seen and peak_max < AUDIO_FLOOR):
		return PackedByteArray()
	last_peak = 0.0
	# 剪掉首尾静音：长静音会让 ASR 在空白段乱猜
	var voiced := _trim_silence(_frames)
	if voiced.is_empty():
		return PackedByteArray()
	var wav := _wav_bytes(voiced, peak_max)
	_dump_wav(wav)
	return wav

## 调试：把最近一次录音留档（user://last_record.wav），排查识别不准时直接听这个文件。
func _dump_wav(wav: PackedByteArray) -> void:
	var file := FileAccess.open("user://last_record.wav", FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer(wav)
	file.close()

## 只保留真正有声音的那一段，前后各留 0.15 秒余量。
func _trim_silence(frames: PackedVector2Array) -> PackedVector2Array:
	if frames.is_empty():
		return frames
	var floor_amp := maxf(AUDIO_FLOOR, peak_max * 0.06)
	var first := 0
	while first < frames.size() and _frame_amp(frames[first]) < floor_amp:
		first += 1
	var last := frames.size() - 1
	while last > first and _frame_amp(frames[last]) < floor_amp:
		last -= 1
	if last <= first:
		return PackedVector2Array()
	var margin := int(_mix_rate * 0.15)
	return frames.slice(maxi(0, first - margin), mini(frames.size(), last + margin))

func _frame_amp(frame: Vector2) -> float:
	return maxf(absf(frame.x), absf(frame.y))

func _ensure_permission() -> bool:
	if OS.get_name() != "Android":
		return true
	if OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
		return true
	OS.request_permissions()
	var waited := 0.0
	while waited < PERMISSION_WAIT:
		await get_tree().create_timer(0.2).timeout
		if OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
			return true
		waited += 0.2
	return false

## 抽样取峰值，避免每帧都遍历（44100 帧/秒）。
func _peak(frames: PackedVector2Array) -> float:
	var step: int = maxi(1, frames.size() / 512)
	var peak := 0.0
	var index := 0
	while index < frames.size():
		var frame: Vector2 = frames[index]
		peak = maxf(peak, absf(frame.x))
		peak = maxf(peak, absf(frame.y))
		index += step
	return peak

## 双声道混成单声道 16-bit PCM，再补 44 字节 WAV 头。
## peak 用于补音量：麦克风普遍录得很小，转写前拉到能听清的电平（最多放大 8 倍）。
func _wav_bytes(frames: PackedVector2Array, peak: float) -> PackedByteArray:
	var gain := clampf(0.7 / maxf(peak, 0.001), 1.0, 8.0)
	var pcm := PackedByteArray()
	pcm.resize(frames.size() * 2)
	var offset := 0
	for frame in frames:
		var sample := clampf((frame.x + frame.y) * 0.5 * gain, -1.0, 1.0)
		pcm.encode_s16(offset, int(sample * 32767.0))
		offset += 2
	var header := PackedByteArray()
	header.resize(44)
	# 四个 ASCII 标记要按正序写：encode_u32 是小端，直接把 0x52494646 写进去会变成 "FFIR"
	_put_ascii(header, 0, "RIFF")
	header.encode_u32(4, 36 + pcm.size())
	_put_ascii(header, 8, "WAVE")
	_put_ascii(header, 12, "fmt ")
	header.encode_u32(16, 16)
	header.encode_u16(20, 1)                          # PCM
	header.encode_u16(22, 1)                          # 单声道
	header.encode_u32(24, _mix_rate)
	header.encode_u32(28, _mix_rate * 2)
	header.encode_u16(32, 2)
	header.encode_u16(34, 16)
	_put_ascii(header, 36, "data")
	header.encode_u32(40, pcm.size())
	header.append_array(pcm)
	return header

## 往固定偏移写 4 个 ASCII 字节（WAV 标记），保证不会被按小端写反。
func _put_ascii(buffer: PackedByteArray, offset: int, text: String) -> void:
	for index in mini(text.length(), 4):
		buffer[offset + index] = text.unicode_at(index)
