extends Node

# Development-only: shows a local browser video on loaded TVs.

const CaptureStream := preload("browser_capture_stream.gd")
const TVTestDisplay := preload("tv_test_display.gd")
const YouTubePlayer := preload("youtube_player.gd")
const VIDEO := "res://mods-unpacked/RoadMedia-SharedPlayer/browser-test.mp4"
const PAGE := "<!doctype html><style>html,body{margin:0;width:100%;height:100%;overflow:hidden;background:#000}video{width:100%;height:100%;object-fit:fill}</style><video muted autoplay loop playsinline src='/fixture.mp4'></video>"
const BROWSER_SIZE := Vector2(320, 240)
const LOAD_TIMEOUT_MS := 15000

var status := ""

var _server: TCPServer
var _clients: Array[Dictionary] = []
var _webview: Control
var _stream: Node
var _display: Node
var _screens: Array[MeshInstance3D] = []
var _url := ""
var _loaded_at := 0
var _started_at := 0
var _first_frame_at := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func is_active() -> bool:
	return _server != null


func frame_count() -> int:
	return _stream.frame_count if is_instance_valid(_stream) else 0


func frames_per_second() -> float:
	var count := frame_count()
	if count < 2:
		return 0.0
	return (count - 1) * 1000.0 / maxf(1.0, Time.get_ticks_msec() - _first_frame_at)


func start(screens: Array[MeshInstance3D]) -> String:
	if is_active():
		return "The browser TV test is already running."
	if screens.is_empty():
		return "No supported TVs found. Load a TV before starting the test."
	if not FileAccess.file_exists(VIDEO):
		return "The browser test video is missing from this build."
	var error: String = YouTubePlayer._load_backend()
	if not error.is_empty():
		return error
	_server = TCPServer.new()
	if _server.listen(0, "127.0.0.1") != OK:
		_server = null
		return "Could not start the local test page server."
	_url = "http://127.0.0.1:%d/capture-test" % _server.get_local_port()

	_webview = ClassDB.instantiate("RoadMediaWebView") as Control
	if not _webview or not _webview.has_method("request_test_capture"):
		if _webview:
			_webview.free()
			_webview = null
		stop()
		return "This native library has no capture support. Restart the game and try again."
	_webview.set("full_window_size", false)
	_webview.set("url", _url)
	_webview.set("devtools", false)
	_webview.set("clipboard", false)
	_webview.set("forward_input_events", false)
	_webview.set("focused_when_created", false)
	_webview.set("incognito", true)
	_webview.set("autoplay", true)
	_webview.set("data_directory", "user://roadmedia/capture_test")
	# Kept outside the game window so only the TV is visible.
	_webview.position = -BROWSER_SIZE * 2
	_webview.size = BROWSER_SIZE
	_loaded_at = 0
	_first_frame_at = 0
	_webview.connect("page_load_finished", func(url: String) -> void:
		if url == _url:
			_loaded_at = Time.get_ticks_msec())
	add_child(_webview)
	if not _webview.call("is_webview_ready"):
		stop()
		return "WebView2 could not start."
	_screens = screens
	_started_at = Time.get_ticks_msec()
	status = "Loading the local browser video..."
	set_process(true)
	return ""


func stop() -> void:
	set_process(false)
	if is_instance_valid(_stream):
		_stream.stop()
		_stream.queue_free()
	_stream = null
	if is_instance_valid(_display):
		_display.stop()
		_display.queue_free()
	_display = null
	if is_instance_valid(_webview):
		_webview.queue_free()
	_webview = null
	for client in _clients:
		client["peer"].disconnect_from_host()
	_clients.clear()
	if _server:
		_server.stop()
	_server = null


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	_serve()
	var now := Time.get_ticks_msec()
	if is_instance_valid(_stream):
		if _stream.frame_count > 0:
			status = "Browser video on TV: %d frames, %.1f fps. Close this window to watch." % [
				_stream.frame_count, frames_per_second()]
	# The short delay lets the video start before the first capture.
	elif _loaded_at > 0 and now - _loaded_at > 500:
		_start_capture()
	elif now - _started_at > LOAD_TIMEOUT_MS:
		_fail("The local test page did not load.")


func _start_capture() -> void:
	_stream = CaptureStream.new()
	_stream.process_mode = Node.PROCESS_MODE_ALWAYS
	_stream.interval_ms = 0
	add_child(_stream)
	_stream.frame_ready.connect(_on_frame)
	_stream.capture_failed.connect(_fail)
	var error: String = _stream.start(_webview)
	if not error.is_empty():
		_fail(error)


func _on_frame(texture: ImageTexture) -> void:
	if is_instance_valid(_display):
		return
	_first_frame_at = Time.get_ticks_msec()
	_display = TVTestDisplay.new()
	add_child(_display)
	var screens: Array[MeshInstance3D] = []
	for screen in _screens:
		if is_instance_valid(screen):
			screens.append(screen)
	var error: String = _display.show_texture(screens, texture)
	_screens.clear()
	if not error.is_empty():
		_fail(error)


func _fail(message: String) -> void:
	stop()
	status = message
	push_warning("RoadMedia browser TV test: " + message)


func _serve() -> void:
	while _server.is_connection_available():
		_clients.append({
			"peer": _server.take_connection(),
			"request": "",
			"response": PackedByteArray(),
			"since": Time.get_ticks_msec(),
		})
	for client in _clients.duplicate():
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - client["since"] > 10000:
			peer.disconnect_from_host()
			_clients.erase(client)
			continue
		if client["response"].is_empty():
			var available := peer.get_available_bytes()
			if available > 0:
				client["request"] += peer.get_utf8_string(mini(available, 8192))
			if client["request"].length() > 16384:
				peer.disconnect_from_host()
				_clients.erase(client)
			elif "\r\n\r\n" in client["request"]:
				client["response"] = _response(client["request"].get_slice(" ", 1))
		else:
			var sent := peer.put_partial_data(client["response"])
			if sent[0] != OK:
				peer.disconnect_from_host()
				_clients.erase(client)
				continue
			client["response"] = client["response"].slice(sent[1])
			client["since"] = Time.get_ticks_msec()
			if client["response"].is_empty():
				peer.disconnect_from_host()
				_clients.erase(client)


func _response(path: String) -> PackedByteArray:
	var code := "200 OK"
	var type := "text/html"
	var body := PackedByteArray()
	if path == "/capture-test":
		body = PAGE.to_utf8_buffer()
	elif path == "/fixture.mp4":
		type = "video/mp4"
		body = FileAccess.get_file_as_bytes(VIDEO)
	else:
		code = "404 Not Found"
	var head := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		code, type, body.size()]
	return head.to_utf8_buffer() + body
