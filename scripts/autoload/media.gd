extends Node
## 后端媒体：商品配图、词条读音、句子朗读（TTS）按需拉取并缓存。
## 任何一步失败都返回 null，调用方回退到本地绘制图标 / 本地音频，不影响开局。

const TTS_DIR := "user://tts"
const IMAGE_MAX := 192
const DOWNLOAD_TIMEOUT := 8.0
const TTS_TIMEOUT := 15.0

var _images: Dictionary = {}
var _audio: Dictionary = {}

## 按 URL 取图片，失败返回 null。
func image(path: String) -> Texture2D:
	var url := Backend.abs_url(path)
	if url.is_empty():
		return null
	if _images.has(url):
		return _images[url]
	var bytes := await _download(url)
	if bytes.is_empty():
		return null
	var picture := Image.new()
	var err := OK
	if bytes.size() > 8 and bytes[0] == 0x89 and bytes[1] == 0x50:
		err = picture.load_png_from_buffer(bytes)
	elif bytes.size() > 4 and bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = picture.load_jpg_from_buffer(bytes)
	else:
		err = picture.load_webp_from_buffer(bytes)
	if err != OK:
		push_warning("[MEDIA] 图片解码失败: %s" % url)
		return null
	_shrink(picture)
	var texture := ImageTexture.create_from_image(picture)
	_images[url] = texture
	return texture

## 取词条读音（后端上传的音频），失败返回 null。
func audio(path: String) -> AudioStream:
	var url := Backend.abs_url(path)
	if url.is_empty():
		return null
	if _audio.has(url):
		return _audio[url]
	var bytes := await _download(url)
	if bytes.is_empty():
		return null
	var stream := _stream_from_bytes(bytes)
	if stream != null:
		_audio[url] = stream
	return stream

## 取句子朗读：优先模板自带音频，其次调后端 TTS 合成（带缓存）。
func sentence_audio(order: Dictionary) -> AudioStream:
	var direct := str(order.get("sentence_audio_url", ""))
	if not direct.is_empty():
		var stream := await audio(direct)
		if stream != null:
			return stream
	var text := str(order.get("sentence", "")).strip_edges()
	if text.is_empty():
		return null
	return await _tts(text)

func _tts(text: String) -> AudioStream:
	var key := text.sha1_text()
	if _audio.has(key):
		return _audio[key]
	var cached := _read_tts_cache(key)
	if cached != null:
		_audio[key] = cached
		return cached
	var data: Dictionary = await Backend.request_json(
		HTTPClient.METHOD_POST, "/api/speaking/tts", {"lang": "en", "text": text}, TTS_TIMEOUT
	)
	if data.is_empty():
		return null
	var encoded := str(data.get("audio", ""))
	if encoded.is_empty():
		return null
	var bytes := Marshalls.base64_to_raw(encoded)
	var stream := _stream_from_bytes(bytes)
	if stream == null:
		return null
	_write_tts_cache(key, bytes)
	_audio[key] = stream
	return stream

func _download(url: String) -> PackedByteArray:
	var http := HTTPRequest.new()
	http.timeout = DOWNLOAD_TIMEOUT
	add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return PackedByteArray()
	var response: Array = await http.request_completed
	http.queue_free()
	if int(response[1]) != 200:
		return PackedByteArray()
	return response[3]

func _stream_from_bytes(bytes: PackedByteArray) -> AudioStream:
	if bytes.size() < 4:
		return null
	if bytes[0] == 0x52 and bytes[1] == 0x49 and bytes[2] == 0x46 and bytes[3] == 0x46:
		return AudioStreamWAV.load_from_buffer(bytes)
	return AudioStreamMP3.load_from_buffer(bytes)

## 电视端内存有限，图片统一缩到小尺寸再进显存。
func _shrink(picture: Image) -> void:
	var longest: int = maxi(picture.get_width(), picture.get_height())
	if longest <= IMAGE_MAX:
		return
	var ratio := float(IMAGE_MAX) / float(longest)
	picture.resize(
		maxi(1, int(picture.get_width() * ratio)), maxi(1, int(picture.get_height() * ratio)), Image.INTERPOLATE_BILINEAR
	)

func _read_tts_cache(key: String) -> AudioStream:
	for ext in ["mp3", "wav"]:
		var path := "%s/%s.%s" % [TTS_DIR, key, ext]
		if not FileAccess.file_exists(path):
			continue
		var stream := _stream_from_bytes(FileAccess.get_file_as_bytes(path))
		if stream != null:
			return stream
	return null

func _write_tts_cache(key: String, bytes: PackedByteArray) -> void:
	if bytes.size() < 4:
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TTS_DIR))
	var is_wav := bytes[0] == 0x52 and bytes[1] == 0x49
	var ext := "wav" if is_wav else "mp3"
	var file := FileAccess.open("%s/%s.%s" % [TTS_DIR, key, ext], FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer(bytes)
	file.close()
