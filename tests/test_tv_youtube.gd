extends SceneTree

# Live check: needs the internet, a published player page, and a foreground window.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the package.")
		return
	var discovery: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_discovery.gd")
	var tv := Node3D.new()
	tv.scene_file_path = discovery.TV_SCENE
	var group := Node3D.new()
	group.name = "ujtv"
	tv.add_child(group)
	var screen := MeshInstance3D.new()
	screen.name = "Kepernyo"
	group.add_child(screen)
	root.add_child(tv)
	var camera := Camera3D.new()
	camera.position = Vector3(-0.074, 0, 0.75)
	root.add_child(camera)

	var selection_script := GDScript.new()
	selection_script.source_code = "extends Node\nvar video_id := \"M7lc1UVf-VE\"\n"
	selection_script.reload()
	var selection: Node = selection_script.new()
	root.add_child(selection)
	# Enable IPC only in this test so the page can report its actual playback state.
	var original: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_youtube.gd")
	var source := original.source_code.replace(
		'"data_directory": "user://roadmedia/tv_webview"',
		'"forward_input_events": true,\n\t\t"data_directory": "user://roadmedia/tv_webview"')
	if source == original.source_code:
		_fail("Could not enable test-only IPC.")
		return
	var instrumented := GDScript.new()
	instrumented.source_code = source
	instrumented.take_over_path("res://mods-unpacked/RoadMedia-SharedPlayer/tv_youtube_instrumented.gd")
	if instrumented.reload() != OK:
		_fail("Could not load the instrumented TV player.")
		return
	var player: Node = instrumented.new()
	root.add_child(player)
	var error: String = player.start(selection, args[1])
	if not error.is_empty():
		_fail(error)
		return

	root.grab_focus()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not await _wait_shown(player, true):
		_fail("The player was not shown over the facing TV (foreground %s, mouse %d, rect %s, window %s)." %
			[player._player.call("is_game_foreground"), Input.mouse_mode, str(player.screen_rect(screen)), str(root.size)])
		return
	var native: Control = player._player
	var report := {"state": -1, "time": -1.0, "volume": -1}
	native.connect("ipc_message", func(message: String) -> void:
		var data: Variant = JSON.parse_string(message)
		if data is Dictionary and data.get("roadmedia") == "test-state":
			report.merge(data, true))
	await create_timer(5.0).timeout
	native.call("eval", """document.querySelector('iframe').contentWindow.postMessage(
		JSON.stringify({event: 'command', func: 'playVideo', args: []}), 'https://www.youtube.com')""")
	if not await _wait_state(native, report, 1):
		_fail("YouTube did not start playing: " + str(report))
		return
	var expected: Rect2 = player.screen_rect(screen)
	if native.get_screen_position() != expected.position or native.size != expected.size:
		_fail("The player does not cover the screen: %s %s, expected %s." % [native.get_screen_position(), native.size, expected])
		return
	print("Player placed over the TV screen at ", expected)

	camera.position.z = 3.0
	if not await _wait_shown(player, false) or player._hint.text.is_empty():
		_fail("A distant TV did not hide the player and show the hint.")
		return
	camera.position.z = 0.75
	camera.rotation.y = PI
	if not await _wait_shown(player, false):
		_fail("The player stayed visible while looking away.")
		return
	await _update_report(native)
	var time_away: float = report.time
	await create_timer(2.5).timeout
	await _update_report(native)
	if report.state != 1 or time_away < 0 or report.time < time_away + 1.0:
		_fail("Video did not continue while looking away: " + str(report))
		return
	player.set_user_volume(0.4)
	await create_timer(0.5).timeout
	await _update_report(native)
	if report.volume != 40:
		_fail("TV volume did not update while looking away: " + str(report))
		return
	camera.rotation.y = 0.0
	if not await _wait_shown(player, true):
		_fail("The player did not return.")
		return
	player.set_controls(true)
	if not player._back.visible:
		_fail("Player controls mode did not open.")
		return
	player.set_controls(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not await _wait_shown(player, false):
		_fail("The player stayed visible over a game menu.")
		return
	if not await _wait_state(native, report, 2):
		_fail("YouTube did not pause over a game menu.")
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not await _wait_state(native, report, 1):
		_fail("YouTube did not resume after closing the menu.")
		return
	player.stop()
	if player.is_active():
		_fail("The TV player did not stop.")
		return
	print("TV YouTube placement test passed.")
	if await _check_pause_resume(player, args[1]):
		quit(0)


# Drives the real YouTube player and has the page report its state back.
func _check_pause_resume(tv: Node, host: String) -> bool:
	var youtube: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_player.gd")
	var holder := Control.new()
	root.add_child(holder)
	var error: String = youtube.open_player(holder, "M7lc1UVf-VE", "", Callable(), host, {
		"forward_input_events": true,
		"autoplay": true,
		"data_directory": "user://roadmedia/tv_webview",
	})
	if not error.is_empty():
		_fail(error)
		return false
	var webview: Control = holder.get_child(0)
	var states: Array[int] = [-1]
	webview.connect("ipc_message", func(message: String) -> void:
		var data: Variant = JSON.parse_string(message)
		if data is Dictionary and data.get("type") == "state":
			states[0] = int(data["state"]))
	webview.connect("page_load_finished", func(_url: String) -> void:
		webview.call("eval", tv.PAGE_SCRIPT))
	await create_timer(6.0).timeout
	for step: Array in [
			["""for (const func of ['mute', 'playVideo']) document.querySelector('iframe').contentWindow.postMessage(
				JSON.stringify({event: 'command', func, args: []}), 'https://www.youtube.com')""", 1, "play"],
			["window.roadMedia.hide()", 2, "pause when hidden"],
			["window.roadMedia.show()", 1, "resume when shown"]]:
		webview.call("eval", step[0])
		var deadline := Time.get_ticks_msec() + 8000
		while states[0] != step[1] and Time.get_ticks_msec() < deadline:
			webview.call("eval", "window.ipc.postMessage(JSON.stringify({type: 'state', state: window.roadMedia ? window.roadMedia.state : -1}))")
			await create_timer(0.25).timeout
		if states[0] != step[1]:
			_fail("YouTube did not %s (state %d)." % [step[2], states[0]])
			return false
		print("YouTube: ", step[2])
		await create_timer(1.0).timeout
	return true


func _wait_shown(player: Node, shown: bool) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while player.is_shown() != shown and Time.get_ticks_msec() < deadline:
		await process_frame
	await create_timer(0.3).timeout
	return player.is_shown() == shown


func _wait_state(webview: Control, report: Dictionary, state: int) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while report.state != state and Time.get_ticks_msec() < deadline:
		await _update_report(webview)
	return report.state == state


func _update_report(webview: Control) -> void:
	webview.call("eval", """window.roadMedia && window.ipc.postMessage(JSON.stringify({
		roadmedia: 'test-state', state: window.roadMedia.state, time: window.roadMedia.time,
		volume: window.roadMedia.volume
	}))""")
	await create_timer(0.5).timeout


func _fail(message: String) -> void:
	printerr(message)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	quit(1)
