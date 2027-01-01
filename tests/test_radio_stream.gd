extends SceneTree

var _stream: Node
var _saw_playing := false
var _probe := ""
var _volume_probe := -1.0
var _expect_failure := false
var _saw_failure := false
var _positions: Array[float] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args.size() > 3 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Expected the packaged mod and audio URL.")
		return
	var player_script: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/radio_stream.gd")
	if not player_script:
		_fail("The packaged radio player is missing.")
		return
	_stream = player_script.new()
	root.add_child(_stream)
	_stream.state_changed.connect(func(text: String) -> void:
		if text == "Station is playing.":
			_saw_playing = true
		elif text.contains("could not play") and not _expect_failure:
			_fail(text))
	_stream.failed.connect(func(_text: String) -> void: _saw_failure = true)
	var error: String = _stream.start(args[1], args[2] if args.size() == 3 else "")
	if not error.is_empty():
		_fail(error)
		return
	_stream._webview.connect("ipc_message", func(message: String) -> void:
		var data: Variant = JSON.parse_string(message)
		if data is Dictionary and data.has("probe"):
			_probe = str(data["probe"])
		elif data is Dictionary and data.has("volume"):
			_volume_probe = float(data["volume"])
		elif data is Dictionary and data.has("position"):
			_positions.append(float(data["position"])))
	var deadline := Time.get_ticks_msec() + 20000
	var next_probe := 0
	while not _saw_playing and Time.get_ticks_msec() < deadline:
		if Time.get_ticks_msec() >= next_probe:
			next_probe = Time.get_ticks_msec() + 1000
			_stream._webview.call("eval", "if (window.radioAudio) window.ipc.postMessage(JSON.stringify({probe:{network:radioAudio.networkState,ready:radioAudio.readyState,error:radioAudio.error && radioAudio.error.code,src:radioAudio.currentSrc}}))")
		await process_frame
	if not _saw_playing:
		_fail("Radio player did not report playback: " + _stream.status + " " + _probe)
		return
	_stream._webview.call("eval", "radioAudio.muted = true")
	_stream.set_volume(0.37)
	_stream._webview.call("eval", "window.ipc.postMessage(JSON.stringify({volume:radioAudio.volume}))")
	await create_timer(0.5).timeout
	if absf(_volume_probe - 0.37) > 0.01:
		_fail("Radio volume did not reach the audio player: " + str(_volume_probe))
		return
	if args.size() == 3 and args[2] == "MP3" and args[1].ends_with("/live.mp3"):
		_stream._webview.call("eval", "window.ipc.postMessage(JSON.stringify({position:radioAudio.currentTime}))")
		await create_timer(8.0).timeout
		_stream._webview.call("eval", "window.ipc.postMessage(JSON.stringify({position:radioAudio.currentTime}))")
		await create_timer(0.5).timeout
		if _positions.size() != 2 or _positions[1] - _positions[0] < 4.0 or _saw_failure:
			_fail("Live MP3 did not continue playing: " + str(_positions))
			return
	_stream.set_volume(0.0)
	_stream.stop()
	if _stream.is_active():
		_fail("Radio player did not stop.")
		return
	if args[1].ends_with("/audio.wav"):
		_expect_failure = true
		error = _stream.start(args[1].trim_suffix("/audio.wav") + "/bad")
		if not error.is_empty():
			_fail(error)
			return
		var error_deadline := Time.get_ticks_msec() + 15000
		while not _saw_failure and Time.get_ticks_msec() < error_deadline:
			await process_frame
		if not _saw_failure:
			_fail("The invalid station did not report a playback failure.")
			return
		_stream.stop()
	print("WebView radio stream started and stopped.")
	quit()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
