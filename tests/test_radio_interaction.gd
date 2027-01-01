extends SceneTree

const RadioInteraction := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_interaction.gd")
const RadioController := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_controller.gd")


class FakeCore extends Node:
	var playing := true

	func mouse_should_be_captured() -> bool:
		return playing


class FakeInteractor extends Node:
	var target: Node


class FakeMount extends Node3D:
	var _look: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture: Script = load("res://tests/fixtures/radio_fixture.gd")
	fixture.take_over_path(RadioController.RADIO_SCRIPT)
	var core := FakeCore.new()
	core.name = "Core"
	root.add_child(core)
	var player := Node.new()
	player.add_to_group("player")
	root.add_child(player)
	var interactor := FakeInteractor.new()
	interactor.name = "Interactor"
	player.add_child(interactor)
	var car := Node3D.new()
	root.add_child(car)
	var radio: Node3D = fixture.new()
	radio.name = "RadioSound"
	car.add_child(radio)
	var knob := Node3D.new()
	radio.add_child(knob)
	var mount := FakeMount.new()
	car.add_child(mount)
	radio.mount = mount
	var other := Node3D.new()
	car.add_child(other)
	var look := Node3D.new()
	car.add_child(look)
	mount._look = look
	var interaction := RadioInteraction.new()
	var opened := [0]
	var blocked := [false]
	interaction.open_browser = func() -> void: opened[0] += 1
	interaction.is_blocked = func() -> bool: return blocked[0]
	root.add_child(interaction)
	interactor.target = knob
	interaction._process(0)
	if not interaction._hint.visible:
		_fail("The radio knob did not show the interaction hint.")
		return
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	key.pressed = true
	interaction._input(key)
	if opened[0] != 1:
		_fail("J did not open the radio browser when aiming at a radio.")
		return
	interactor.target = mount
	if not interaction._can_open():
		_fail("The radio mount was not recognized.")
		return
	interactor.target = look
	if not interaction._can_open():
		_fail("The radio's visible mount was not recognized.")
		return
	interactor.target = other
	if interaction._can_open():
		_fail("An unrelated part of the vehicle was mistaken for a radio.")
		return
	interaction._input(key)
	interactor.target = knob
	blocked[0] = true
	interaction._input(key)
	blocked[0] = false
	core.playing = false
	interaction._input(key)
	core.playing = true
	key.echo = true
	interaction._input(key)
	key.echo = false
	key.ctrl_pressed = true
	interaction._input(key)
	if opened[0] != 1:
		_fail("The browser opened with an invalid target, menu, or key state.")
		return
	interaction._next_update = 0
	core.playing = false
	interaction._process(0)
	if interaction._hint.visible:
		_fail("The interaction hint remained visible in a menu.")
		return
	print("Radio focus, hint, keypress, and menu guards passed.")
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
