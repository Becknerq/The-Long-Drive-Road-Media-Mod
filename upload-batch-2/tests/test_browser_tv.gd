extends SceneTree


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
	var original := StandardMaterial3D.new()
	screen.material_override = original
	group.add_child(screen)
	root.add_child(tv)

	var test: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/browser_tv_test.gd").new()
	root.add_child(test)
	var error: String = test.start(discovery.find_screens(root))
	if not error.is_empty():
		_fail(error)
		return
	var deadline := Time.get_ticks_msec() + 20000
	while test.frame_count() < 3 and test.is_active() and Time.get_ticks_msec() < deadline:
		await process_frame
	if test.frame_count() < 3 or screen.material_override == original:
		_fail("No browser frames reached the TV screen: " + test.status)
		return
	var texture: Texture2D = screen.material_override.albedo_texture
	var first := texture.get_image().get_data()
	var changed := 0
	var last_count: int = test.frame_count()
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and test.is_active():
		await process_frame
		if test.frame_count() > last_count:
			last_count = test.frame_count()
			if texture.get_image().get_data() != first:
				changed += 1
	if changed < 3:
		_fail("The TV image did not advance while the browser was off-screen.")
		return
	print("Browser TV test passed: %s, %d changed frames, %.1f fps." % [
		texture.get_size(), changed, test.frames_per_second()])
	test.stop()
	if screen.material_override != original or test.is_active():
		_fail("Stopping did not restore the TV screen.")
		return
	test.queue_free()

	var mod: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/mod_main.gd").new()
	root.add_child(mod)
	mod._open_window()
	await process_frame
	var button := _find_button(mod._window, "Test browser TV")
	if not button:
		_fail("The development package has no browser TV button.")
		return
	button.pressed.emit()
	mod._window.queue_free()
	deadline = Time.get_ticks_msec() + 20000
	while screen.material_override == original and Time.get_ticks_msec() < deadline:
		await process_frame
	if screen.material_override == original:
		_fail("The TV did not keep playing after the menu closed.")
		return
	mod._open_window()
	await process_frame
	button = _find_button(mod._window, "Stop browser TV")
	if not button:
		_fail("The reopened menu cannot stop the browser TV.")
		return
	button.pressed.emit()
	if screen.material_override != original:
		_fail("The stop button did not restore the TV screen.")
		return
	print("Browser TV menu button passed.")
	quit(0)


func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text:
		return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found:
			return found
	return null


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
