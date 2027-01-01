extends SceneTree


class FakeCore extends Node:
	var mouse_requests := 0

	func mouse_should_be_captured() -> bool:
		return mouse_requests == 0

	func request_free_mouse(_owner: Node) -> void:
		mouse_requests += 1

	func release_free_mouse(_owner: Node) -> void:
		mouse_requests -= 1


class FakeInteractor extends Node:
	var target: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Expected the development package.")
		return
	var fixture: Script = load("res://tests/fixtures/radio_fixture.gd")
	fixture.take_over_path("res://addons/tld_items/tld_radio.gd")
	var core := FakeCore.new()
	core.name = "Core"
	root.add_child(core)
	var player := Node.new()
	player.add_to_group("player")
	root.add_child(player)
	var interactor := FakeInteractor.new()
	interactor.name = "Interactor"
	player.add_child(interactor)
	var radio: Node3D = fixture.new()
	root.add_child(radio)
	var knob := Node3D.new()
	radio.add_child(knob)
	interactor.target = knob
	var mod: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/mod_main.gd").new()
	root.add_child(mod)
	await process_frame
	var press := InputEventKey.new()
	press.physical_keycode = KEY_J
	press.pressed = true
	Input.parse_input_event(press)
	await process_frame
	if not is_instance_valid(mod._radio_browser) or mod._radio_browser.controller != mod._radio:
		_fail("The packaged J shortcut did not open the radio browser.")
		return
	if core.mouse_requests != 1 or is_instance_valid(mod._window):
		_fail("The shortcut did not open the radio browser directly with a free mouse.")
		return
	mod._radio_browser.queue_free()
	await process_frame
	await process_frame
	if core.mouse_requests != 0:
		_fail("Closing the radio browser did not release its mouse request.")
		return
	print("Packaged radio shortcut and menu lifecycle passed.")
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
