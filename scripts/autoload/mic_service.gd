extends Node
## 麦克风录音：把孩子的口语回答录成 WAV，交后端转写，不依赖树莓派语音网关。
## 录音挂在 Master 总线上的 AudioEffectRecord，统一输出 16-bit PCM。

var _effect: AudioEffectRecord
var recording := false

func _ready() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	_effect = AudioEffectRecord.new()
	_effect.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(bus, _effect)
	print("[MIC] inputs=%s" % [AudioServer.get_input_device_list()])

## 系统是否存在可用的输入设备（手机/电视上还要先拿到录音权限）。
func has_input() -> bool:
	return not AudioServer.get_input_device_list().is_empty()

## 开始录音；没有输入设备或正在录时返回 false。
func start_recording() -> bool:
	if _effect == null or recording:
		return false
	if OS.get_name() == "Android":
		OS.request_permissions()
	if not has_input():
		return false
	_effect.set_recording_active(true)
	recording = true
	return true

## 结束录音，按 WAV 文件格式返回字节；没录到内容返回空。
func stop_recording() -> PackedByteArray:
	if not recording:
		return PackedByteArray()
	recording = false
	_effect.set_recording_active(false)
	var clip: AudioStreamWAV = _effect.get_recording()
	if clip == null or clip.data.is_empty():
		return PackedByteArray()
	return _wav_bytes(clip)

## 给 PCM 数据补一个 44 字节 WAV 头，后端转写接口按文件处理。
func _wav_bytes(clip: AudioStreamWAV) -> PackedByteArray:
	var channels := 2 if clip.stereo else 1
	var data := clip.data
	var header := PackedByteArray()
	header.resize(44)
	header.encode_u32(0, 0x52494646)                     # "RIFF"
	header.encode_u32(4, 36 + data.size())
	header.encode_u32(8, 0x57415645)                     # "WAVE"
	header.encode_u32(12, 0x666D7420)                    # "fmt "
	header.encode_u32(16, 16)
	header.encode_u16(20, 1)                             # PCM
	header.encode_u16(22, channels)
	header.encode_u32(24, clip.mix_rate)
	header.encode_u32(28, clip.mix_rate * channels * 2)
	header.encode_u16(32, channels * 2)
	header.encode_u16(34, 16)
	header.encode_u32(36, 0x64617461)                    # "data"
	header.encode_u32(40, data.size())
	header.append_array(data)
	return header
