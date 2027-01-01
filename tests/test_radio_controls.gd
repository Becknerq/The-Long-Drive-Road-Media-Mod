extends SceneTree

const RadioController := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_controller.gd")


class FakeStream extends Node:
	var volume := -1.0
	var playing := false

	func is_active() -> bool:
		return true

	func is_playing() -> bool:
		return playing

	func set_volume(value: float) -> void:
		volume = value

	func stop() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture: Script = load("res://tests/fixtures/radio_fixture.gd")
	fixture.take_over_path(RadioController.RADIO_SCRIPT)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var radio: Node3D = fixture.new()
	radio.position = Vector3(1, 0, 0)
	root.add_child(radio)
	AudioServer.add_bus()
	var music_bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(music_bus, "RadioFixtureMusic")
	radio._ch.bus = "RadioFixtureMusic"
	radio._ch2.bus = "RadioFixtureMusic"
	radio._static.bus = "RadioFixtureMusic"
	var controller := RadioController.new()
	root.add_child(controller)
	controller._stream.queue_free()
	var stream := FakeStream.new()
	controller.add_child(stream)
	controller._stream = stream
	controller._station_id = "01234567-89ab-cdef-0123-456789abcdef"
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if radio._ch.bus != "RadioFixtureMusic":
		_fail("The game radio was muted before the internet station started.")
		return
	stream.playing = true
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if controller._radio != radio or stream.volume < 0.9:
		_fail("Powered nearby radio was not discovered or audible.")
		return
	var bus := AudioServer.get_bus_index(controller._bus_name)
	if bus < 0 or not AudioServer.is_bus_mute(bus) or radio._ch.bus != controller._bus_name:
		_fail("Original radio audio was not muted.")
		return
	radio.on = false
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if stream.volume != 0.0:
		_fail("Turning off the radio did not mute internet audio.")
		return
	if not controller.status.contains("turn on"):
		_fail("The browser did not explain why the radio was silent.")
		return
	radio.on = true
	radio.powered = false
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if stream.volume != 0.0:
		_fail("An unpowered radio was audible.")
		return
	radio.powered = true
	radio.position = Vector3(10, 0, 0)
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if absf(stream.volume - 0.2) > 0.01:
		_fail("Radio volume did not fade with distance.")
		return
	radio.volume = 5
	controller.set_user_volume(0.5)
	controller._process(0.0)
	if absf(stream.volume - 0.05) > 0.001:
		_fail("Radio slider did not multiply the knob and distance volume.")
		return
	controller.set_user_volume(0.0)
	controller._process(0.0)
	if stream.volume != 0.0 or not controller.status.contains("Road Media"):
		_fail("Radio volume slider did not mute or explain the mute.")
		return
	controller.set_user_volume(1.0)
	radio.volume = 10
	radio.position = Vector3(20, 0, 0)
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if stream.volume != 0.0 or radio._ch.bus != "RadioFixtureMusic":
		_fail("Moving out of range did not restore the game's audio.")
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	root.add_child(viewport)
	var viewport_camera := Camera3D.new()
	viewport.add_child(viewport_camera)
	viewport_camera.make_current()
	radio.reparent(viewport)
	radio.position = Vector3(1, 0, 0)
	camera.position = Vector3(100, 0, 0)
	controller._next_scan = 0
	controller._next_update = 0
	controller._process(0.0)
	if controller._radio != radio or stream.volume < 0.9:
		_fail("Radio in a subviewport was not detected using its own camera.")
		return
	controller.stop_here()
	if radio._ch.bus != "RadioFixtureMusic" or radio._ch2.bus != "RadioFixtureMusic" or radio._static.bus != "RadioFixtureMusic":
		_fail("Stopping did not restore the game's audio buses.")
		return
	var bus_name: String = controller._bus_name
	controller.queue_free()
	await process_frame
	if AudioServer.get_bus_index(bus_name) >= 0:
		_fail("The temporary audio bus was not removed.")
		return
	print("Radio power, volume, and audio restoration passed.")
	quit()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
