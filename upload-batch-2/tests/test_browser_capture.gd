extends SceneTree

const CaptureStream := preload("res://tests/browser_capture_stream.gd")

var webview: Control
var page_ready := false
var capture_error := ""
var blank_ready := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the prototype package.")
		return
	var backend: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_player.gd")
	var error: String = backend._load_backend()
	if not error.is_empty():
		_fail(error)
		return
	webview = ClassDB.instantiate("RoadMediaWebView") as Control
	webview.set("full_window_size", false)
	webview.set("url", args[1])
	webview.set("devtools", false)
	webview.set("clipboard", false)
	webview.set("forward_input_events", false)
	webview.set("incognito", true)
	webview.set("autoplay", true)
	webview.set("data_directory", "user://roadmedia/capture_test")
	webview.size = Vector2(320, 240)
	webview.connect("page_load_finished", func(url: String) -> void:
		if url == args[1]:
			page_ready = true
		elif url == "about:blank":
			blank_ready = true)
	root.add_child(webview)
	if not webview.call("is_webview_ready") or not webview.has_method("request_test_capture"):
		_fail("The prototype WebView did not initialize.")
		return
	var deadline := Time.get_ticks_msec() + 15000
	while not page_ready and Time.get_ticks_msec() < deadline:
		await process_frame
	if not page_ready:
		_fail("The local test page did not load.")
		return
	await create_timer(0.7).timeout

	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 2)
	viewport.add_child(camera)
	var screen := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 1.5)
	screen.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen.material_override = material
	viewport.add_child(screen)
	await RenderingServer.frame_post_draw
	var blank_frame := viewport.get_texture().get_image().get_data()

	var stream := CaptureStream.new()
	root.add_child(stream)
	stream.frame_ready.connect(func(texture: ImageTexture) -> void: material.albedo_texture = texture)
	stream.capture_failed.connect(func(message: String) -> void: capture_error = message)
	error = stream.start(webview)
	if not error.is_empty():
		_fail(error)
		return
	var first_frame: PackedByteArray
	var captured := 0
	var previous_count := 0
	for index in range(5):
		deadline = Time.get_ticks_msec() + 5000
		while stream.frame_count <= previous_count and capture_error.is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		if not capture_error.is_empty() or stream.frame_count <= previous_count:
			_fail("Capture did not complete: " + capture_error)
			return
		previous_count = stream.frame_count
		if stream.texture.get_width() < 200 or stream.texture.get_height() < 200:
			_fail("Capture did not produce a valid player image.")
			return
		await RenderingServer.frame_post_draw
		var rendered := viewport.get_texture().get_image()
		if rendered == null or rendered.is_empty():
			_fail("The 3D viewport did not render.")
			return
		var pixels := rendered.get_data()
		if index == 0:
			if pixels == blank_frame:
				_fail("The captured browser image was not rendered on the 3D screen.")
				return
			first_frame = pixels
		elif pixels != first_frame:
			captured += 1
	stream.stop()
	if captured < 2:
		_fail("The captured video did not visibly advance on the 3D screen.")
		return
	print("Local browser-to-3D capture passed: %d changed frames, average capture %d ms." % [captured, stream.capture_time_ms / stream.frame_count])
	deadline = Time.get_ticks_msec() + 5000
	while webview.call("test_capture_status") == "pending" and Time.get_ticks_msec() < deadline:
		await process_frame
	if webview.call("test_capture_status") == "ready":
		webview.call("take_test_capture")
	if webview.call("test_capture_status") != "idle":
		_fail("Could not finish the last local capture.")
		return
	webview.call("load_url", "about:blank")
	deadline = Time.get_ticks_msec() + 5000
	while not blank_ready and Time.get_ticks_msec() < deadline:
		await process_frame
	if not blank_ready:
		_fail("Could not navigate away from the test page.")
		return
	if webview.call("request_test_capture") or not str(webview.call("test_capture_status")).begins_with("error:"):
		_fail("Capture was allowed outside the local test page.")
		return
	print("Non-test page capture was rejected as expected.")
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
