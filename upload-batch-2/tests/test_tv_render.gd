extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the packaged mod.")
		return
	var display_script: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_test_display.gd")
	var display: Node = display_script.new()
	root.add_child(display)
	var screen := MeshInstance3D.new()
	root.add_child(screen)
	var screens: Array[MeshInstance3D] = [screen]
	var error: String = display.start(screens)
	if not error.is_empty():
		_fail(error)
		return
	await create_timer(0.7).timeout
	await RenderingServer.frame_post_draw
	var material := screen.material_override as StandardMaterial3D
	var first := material.albedo_texture.get_image()
	await create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	var second := material.albedo_texture.get_image()
	if first == null or second == null or first.get_size() != Vector2i(640, 480):
		_fail("The TV viewport did not produce the expected image.")
		return
	if first.get_data() == second.get_data():
		_fail("The test video did not advance to another frame.")
		return
	var pixel := second.get_pixel(30, 30)
	if pixel.r + pixel.g + pixel.b < 0.05:
		_fail("The test video frame was unexpectedly blank.")
		return
	display.stop()
	if screen.material_override != null:
		_fail("The TV screen material was not restored.")
		return
	print("Packaged TV test video produced changing frames.")
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
