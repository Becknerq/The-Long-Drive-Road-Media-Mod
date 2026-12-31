extends Node

signal frame_ready(texture: ImageTexture)
signal capture_failed(message: String)

const CAPTURE_INTERVAL_MS := 100
const CAPTURE_TIMEOUT_MS := 5000

var texture: ImageTexture
var frame_count := 0
var capture_time_ms := 0
var interval_ms := CAPTURE_INTERVAL_MS
var _webview: Control
var _started_at := 0
var _next_capture := 0


func start(webview: Control) -> String:
	if is_instance_valid(_webview):
		return "The local capture stream is already running."
	if not is_instance_valid(webview) or not webview.has_method("request_test_capture"):
		return "The local capture prototype is unavailable."
	if webview.call("test_capture_status") != "idle":
		return "The previous capture has not been consumed."
	_webview = webview
	set_process(true)
	return ""


func stop() -> void:
	set_process(false)
	_webview = null


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	if not is_instance_valid(_webview):
		_fail("The local test WebView was closed.")
		return
	var status: String = _webview.call("test_capture_status")
	var now := Time.get_ticks_msec()
	if status == "pending":
		if now - _started_at > CAPTURE_TIMEOUT_MS:
			_fail("The local browser capture timed out.")
		return
	if status == "ready":
		var bytes: PackedByteArray = _webview.call("take_test_capture")
		var image := Image.new()
		if image.load_jpg_from_buffer(bytes) != OK or image.is_empty():
			_fail("The local browser returned an invalid capture.")
			return
		if texture == null:
			texture = ImageTexture.create_from_image(image)
		elif Vector2i(texture.get_size()) != image.get_size():
			texture.set_image(image)
		else:
			texture.update(image)
		frame_count += 1
		capture_time_ms += now - _started_at
		frame_ready.emit(texture)
		_next_capture = now + interval_ms
	elif status != "idle":
		_fail("Local browser capture failed: " + status)
		return
	if status == "idle" and now >= _next_capture:
		_started_at = now
		if not _webview.call("request_test_capture"):
			_fail("Could not start local capture: " + str(_webview.call("test_capture_status")))


func _fail(message: String) -> void:
	stop()
	capture_failed.emit(message)
