extends SceneTree

const STATION := "766a0b33-3936-458b-ab92-db8500dccaf9"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 1 or args.size() > 3 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Expected the development package.")
		return
	var controller_script: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/radio_controller.gd")
	if not controller_script:
		_fail("The packaged radio controller is missing.")
		return
	var fixture: Script = load("res://tests/fixtures/radio_fixture.gd")
	fixture.take_over_path("res://addons/tld_items/tld_radio.gd")
	var container: Node = root
	if args.size() == 3 and args[2] == "subviewport":
		var viewport := SubViewport.new()
		viewport.size = Vector2i(640, 480)
		root.add_child(viewport)
		container = viewport
	var camera := Camera3D.new()
	container.add_child(camera)
	camera.make_current()
	var radio: Node3D = fixture.new()
	radio.position = Vector3(1, 0, 0)
	container.add_child(radio)
	var controller: Node = controller_script.new()
	root.add_child(controller)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	var error: String = controller.play_local(args[1] if args.size() >= 2 else STATION)
	if not error.is_empty():
		_fail(error)
		return
	var deadline := Time.get_ticks_msec() + 45000
	while not controller._stream.is_playing() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not controller._stream.is_playing():
		_fail("Station did not start: " + controller.status)
		return
	await create_timer(0.5).timeout
	if controller._radio != radio or radio._ch.bus != controller._bus_name:
		_fail("The game radio was not connected to the stream.")
		return
	controller.stop_here()
	if radio._ch.bus != "Master":
		_fail("The original radio bus was not restored.")
		return
	print("Directory lookup, live audio, and radio controls passed.")
	quit()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
