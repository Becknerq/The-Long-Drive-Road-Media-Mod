extends SceneTree


class FakePlayer extends Control:
	var scripts: Array[String] = []
	var webview_visible := true

	func eval(script: String) -> void:
		scripts.append(script)

	func is_game_foreground() -> bool:
		return true

	func set_webview_visible(value: bool) -> void:
		webview_visible = value

	func set_input_enabled(_value: bool) -> void:
		pass

	func focus_parent() -> void:
		pass

	func resize() -> void:
		pass


class FakeStream extends Node:
	var frame_count := 2

	func stop() -> void:
		pass


class FakeSelection extends Node:
	var video_id := "M7lc1UVf-VE"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the development package.")
		return
	var discovery: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_discovery.gd")
	var tv := Node3D.new()
	tv.scene_file_path = discovery.TV_SCENE
	var group := Node3D.new()
	group.name = "ujtv"
	tv.add_child(group)
	var screen := MeshInstance3D.new()
	screen.name = "Kepernyo"
	screen.mesh = QuadMesh.new()
	group.add_child(screen)
	root.add_child(tv)
	var camera := Camera3D.new()
	camera.position.z = 0.6
	root.add_child(camera)
	camera.make_current()
	var selection := FakeSelection.new()
	root.add_child(selection)
	await process_frame

	var model: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_model_youtube.gd").new()
	root.add_child(model)
	var holder := Control.new()
	model.add_child(holder)
	var native := FakePlayer.new()
	holder.add_child(native)
	var stream := FakeStream.new()
	model.add_child(stream)
	model._selection = selection
	model._video_id = selection.video_id
	model._webview = native
	model._stream = stream
	model._screens.assign([screen])
	model._loaded_at = 1
	model._first_frame_at = Time.get_ticks_msec()
	model._next_update = 0
	camera.rotation.y = PI
	model._process(0.0)
	if stream.is_processing() or _contains(native.scripts, ".hide()") or _contains(native.scripts, "pauseVideo"):
		_fail("Looking away paused the model player instead of only stopping capture.")
		return
	model.set_user_volume(0.25)
	if not _contains(native.scripts, "setVolume(25)"):
		_fail("The model volume did not update while looking away.")
		return
	camera.position.z = 20
	model._next_update = 0
	model._process(0.0)
	if not _contains(native.scripts, "setVolume(0)"):
		_fail("The model player was not muted out of range.")
		return
	camera.position.z = 0.6
	camera.rotation.y = 0
	model._next_update = 0
	model._process(0.0)
	if not stream.is_processing():
		_fail("Model capture did not resume when facing the TV.")
		return
	model.toggle_pause()
	if not _contains(native.scripts, "pauseVideo"):
		_fail("Explicit model pause was not preserved.")
		return
	model.stop()

	var overlay: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_youtube.gd").new()
	root.add_child(overlay)
	var overlay_holder := Control.new()
	overlay.add_child(overlay_holder)
	var overlay_native := FakePlayer.new()
	overlay_holder.add_child(overlay_native)
	overlay._player = overlay_native
	overlay._selection = selection
	overlay._video_id = selection.video_id
	overlay._screens.assign([screen])
	overlay._screen = screen
	overlay._hint = Label.new()
	overlay.add_child(overlay._hint)
	overlay._shown = true
	# The headless display server cannot capture the mouse.
	overlay._controls = true
	camera.rotation.y = PI
	overlay._process(0.0)
	if overlay_native.webview_visible or _contains(overlay_native.scripts, ".hide()"):
		_fail("Looking away paused the overlay instead of only hiding it: mouse mode %d, scripts %s." %
			[Input.mouse_mode, str(overlay_native.scripts)])
		return
	var menu := Node.new()
	root.add_child(menu)
	overlay.menu = menu
	overlay._process(0.0)
	if not _contains(overlay_native.scripts, ".hide()"):
		_fail("The overlay did not pause when a menu opened.")
		return
	overlay.menu = null
	overlay._controls = true
	overlay._process(0.0)
	if not _contains(overlay_native.scripts, ".show()"):
		_fail("The overlay did not resume when the menu closed.")
		return
	overlay.stop()
	print("TV look-away, capture, volume, and pause controls passed.")
	quit(0)


func _contains(scripts: Array[String], text: String) -> bool:
	for script in scripts:
		if script.contains(text):
			return true
	return false


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
