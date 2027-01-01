extends Node

# Development-only: draws the official YouTube player onto the TV model's screen.
# Nothing is downloaded or saved; frame capture pauses while no TV is in view.

const CaptureStream := preload("browser_capture_stream.gd")
const TVTestDisplay := preload("tv_test_display.gd")
const TVDiscovery := preload("tv_discovery.gd")
const TVYouTube := preload("tv_youtube.gd")
const YouTubePlayer := preload("youtube_player.gd")
# Matches the screen's shape and stays above YouTube's 200px minimum.
const PLAYER_SIZE := Vector2(480, 352)
const MAX_DISTANCE := 15.0
const LOAD_TIMEOUT_MS := 20000
const READY_TIMEOUT_MS := 30000
const PING_TIMEOUT_MS := 2000
const CONFIG_PATH := "user://roadmedia_player.cfg"
const DEFAULT_HOST := "https://road-media-player.surge.sh"
# Preloads the video muted, holds it paused, then starts it on the host's signal.
const SYNC_SCRIPT := """(() => {
	const frame = document.querySelector('iframe');
	const player = window.roadMedia;
	if (!frame || !player || player.prepare) return;
	const origin = 'https://www.youtube.com';
	const command = (func, args = []) => frame.contentWindow.postMessage(JSON.stringify({event: 'command', func, args}), origin);
	let preparing = false;
	let live = false;
	let timer = 0;
	player.time = 0;
	player.timeAt = 0;
	window.addEventListener('message', (event) => {
		if (event.origin !== origin || event.source !== frame.contentWindow) return;
		let data;
		try { data = JSON.parse(event.data); } catch { return; }
		if (data.info && typeof data.info.currentTime === 'number') {
			player.time = data.info.currentTime;
			player.timeAt = Date.now();
		}
		if (preparing && player.state === 1 && player.time > 0) {
			preparing = false;
			clearInterval(timer);
			// A video that was just loaded is only this far in when it is a livestream.
			live = player.time > 30;
			command('pauseVideo');
			if (!live) command('seekTo', [0, true]);
			window.ipc.postMessage(JSON.stringify({roadmedia: 'ready'}));
		}
	});
	player.prepare = () => {
		preparing = true;
		const attempt = () => { command('mute'); command('playVideo'); };
		attempt();
		timer = setInterval(attempt, 1000);
	};
	const toLive = () => command('seekTo', [player.time + 86400, true]);
	player.go = () => {
		preparing = false;
		clearInterval(timer);
		if (live) toLive();
		command('unMute');
		command('playVideo');
	};
	player.catchUp = (seconds) => {
		if (live) toLive();
		else if (Math.abs(player.time - seconds) > 1) command('seekTo', [seconds, true]);
	};
})();"""

var status := ""
# Set by the mod to end other TV playback when the host starts this one.
var stop_others := Callable()

var _selection: Node
var _video_id := ""
var _host := ""
var _webview: Control
var _stream: Node
var _display: Node
var _screens: Array[MeshInstance3D] = []
var _loaded_at := 0
var _started_at := 0
var _first_frame_at := 0
var _visible := true
var _paused := false
var _volume := -1
var _user_volume := 1.0
var _next_update := 0
var _holding := false
var _prepared := false
# Game time at which the shared playback began, or 0 when not synchronized.
var _go_at := 0
var _session := 0
var _waiting: Array[int] = []
var _round_trips := {}
var _ready_deadline := 0
var _ping_deadline := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func is_active() -> bool:
	return is_instance_valid(_webview)


func frame_count() -> int:
	return _stream.frame_count if is_instance_valid(_stream) else 0


func set_user_volume(value: float) -> void:
	_user_volume = clampf(value, 0.0, 1.0)
	_volume = -1
	_next_update = 0
	if is_instance_valid(_webview) and _loaded_at > 0:
		_update_volume()


func start(selection: Node, host: String, hold := false) -> String:
	if is_active():
		return "YouTube is already on the TV model."
	var origin := YouTubePlayer.surge_origin(host)
	if origin.is_empty():
		return "Enter your surge.sh address to use YouTube on the TV."
	if selection.video_id.is_empty():
		return "Choose a shared video first."
	_screens = TVDiscovery.find_screens(get_tree().root)
	if _screens.is_empty():
		return "No supported TVs found. Load a TV first."
	_selection = selection
	_video_id = selection.video_id
	_host = origin
	var holder := Control.new()
	add_child(holder)
	var error := YouTubePlayer.open_player(holder, _video_id, "", Callable(), origin, {
		"focused_when_created": false,
		"autoplay": true,
		"forward_input_events": true,
		"data_directory": "user://roadmedia/tv_webview",
	})
	if not error.is_empty():
		holder.queue_free()
		return error
	_webview = holder.get_child(0)
	if not _webview.has_method("request_test_capture"):
		stop()
		return "This native library has no capture support. Restart the game and try again."
	_webview.custom_minimum_size = Vector2.ZERO
	# Kept outside the game window so the picture only appears on the TV.
	_webview.position = -PLAYER_SIZE * 2
	_webview.size = PLAYER_SIZE
	_webview.call("resize")
	_webview.call("set_input_enabled", false)
	_loaded_at = 0
	_webview.connect("page_load_finished", func(_url: String) -> void:
		_webview.call("eval", TVYouTube.PAGE_SCRIPT)
		_webview.call("eval", SYNC_SCRIPT)
		_webview.call("eval", "window.roadMedia && window.roadMedia.setVolume(%d)" %
			TVDiscovery.volume_percent(_screens, _user_volume))
		_loaded_at = Time.get_ticks_msec())
	_webview.connect("ipc_message", _on_page_message)
	_holding = hold
	_prepared = false
	_go_at = 0
	_started_at = Time.get_ticks_msec()
	_visible = true
	_paused = false
	_volume = -1
	status = "Loading YouTube onto the TV..."
	set_process(true)
	return ""


func play_for_everyone(selection: Node, host: String) -> String:
	if not selection.can_change_selection():
		return "Only the host can start the video for everyone."
	stop()
	var error := start(selection, host, true)
	if not error.is_empty():
		return error
	_waiting.clear()
	for peer in multiplayer.get_peers():
		_waiting.append(peer)
	_ready_deadline = Time.get_ticks_msec() + READY_TIMEOUT_MS
	if not _waiting.is_empty():
		_prepare.rpc(_session, _video_id)
	return ""


@rpc("authority", "call_remote", "reliable")
func _prepare(session: int, video_id: String) -> void:
	var parent := get_parent()
	var selection: Node = parent.get_node_or_null("SharedSelection")
	if multiplayer.get_remote_sender_id() != 1 or not selection or selection.video_id != video_id:
		return
	if stop_others.is_valid():
		stop_others.call()
	stop()
	var config := ConfigFile.new()
	var host := ""
	if config.load(CONFIG_PATH) == OK:
		host = str(config.get_value("youtube", "surge_origin", ""))
	if YouTubePlayer.surge_origin(host).is_empty():
		host = DEFAULT_HOST
	var error := start(selection, host, true)
	_session = session
	if not error.is_empty():
		status = error
		_ready_report.rpc_id(1, session)


@rpc("any_peer", "call_remote", "reliable")
func _ready_report(session: int) -> void:
	if multiplayer.is_server() and session == _session:
		_waiting.erase(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "reliable")
func _ping(session: int, sent_at: int) -> void:
	if multiplayer.get_remote_sender_id() == 1:
		_pong.rpc_id(1, session, sent_at)


@rpc("any_peer", "call_remote", "reliable")
func _pong(session: int, sent_at: int) -> void:
	if multiplayer.is_server() and session == _session:
		_round_trips[multiplayer.get_remote_sender_id()] = Time.get_ticks_msec() - sent_at


@rpc("authority", "call_remote", "reliable")
func _go(session: int, delay_ms: int) -> void:
	if multiplayer.get_remote_sender_id() == 1 and session == _session:
		_begin_after(delay_ms)


# Host: wait for everyone to load, measure their pings, then start all together.
func _coordinate(now: int) -> void:
	if _ping_deadline == 0:
		if (_prepared and _waiting.is_empty()) or now > _ready_deadline:
			_round_trips.clear()
			_ping_deadline = now + PING_TIMEOUT_MS
			for peer in multiplayer.get_peers():
				_ping.rpc_id(peer, _session, now)
		return
	if _round_trips.size() < multiplayer.get_peers().size() and now < _ping_deadline:
		return
	var slowest := 0
	for peer: int in _round_trips:
		slowest = maxi(slowest, _round_trips[peer])
	for peer in multiplayer.get_peers():
		if _round_trips.has(peer):
			_go.rpc_id(peer, _session, (slowest - _round_trips[peer]) / 2)
	_ready_deadline = 0
	_ping_deadline = 0
	_begin_after(slowest / 2)


func _begin_after(delay_ms: int) -> void:
	var session := _session
	if delay_ms > 0:
		await get_tree().create_timer(delay_ms / 1000.0).timeout
	if session != _session or not is_active():
		return
	_holding = false
	_go_at = Time.get_ticks_msec()
	# Give playback a moment to begin before updating its display and volume.
	_next_update = _go_at + 1500
	_webview.call("eval", "window.roadMedia && window.roadMedia.go && window.roadMedia.go()")


func _on_page_message(message: String) -> void:
	var data: Variant = JSON.parse_string(message)
	if not data is Dictionary or data.get("roadmedia") != "ready" or not _holding:
		return
	_prepared = true
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		_ready_report.rpc_id(1, _session)


func _catch_up() -> void:
	if _go_at > 0:
		var seconds := (Time.get_ticks_msec() - _go_at) / 1000.0
		_webview.call("eval", "window.roadMedia && window.roadMedia.catchUp && window.roadMedia.catchUp(%f)" % seconds)


func stop() -> void:
	set_process(false)
	_holding = false
	_go_at = 0
	_ready_deadline = 0
	_ping_deadline = 0
	if multiplayer.is_server():
		_session += 1
	if is_instance_valid(_stream):
		_stream.stop()
		_stream.queue_free()
	_stream = null
	if is_instance_valid(_display):
		_display.stop()
		_display.queue_free()
	_display = null
	if is_instance_valid(_webview):
		_webview.get_parent().queue_free()
	_webview = null
	_screens.clear()


func toggle_pause() -> void:
	if not is_active() or _holding:
		return
	_paused = not _paused
	_command("pauseVideo" if _paused else "playVideo")
	if not _paused:
		_catch_up()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_active() or not key or not key.pressed or key.echo:
		return
	if key.ctrl_pressed and key.shift_pressed and key.physical_keycode == KEY_P:
		get_viewport().set_input_as_handled()
		toggle_pause()


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _selection.video_id != _video_id:
		var selection := _selection
		var host := _host
		stop()
		var error := start(selection, host)
		if not error.is_empty():
			status = error
		return
	if not is_instance_valid(_stream):
		# The delay lets the YouTube frame reload with its control interface.
		if _loaded_at > 0 and now - _loaded_at > 2500:
			_command("playVideo") if not _holding else _webview.call("eval", "window.roadMedia && window.roadMedia.prepare && window.roadMedia.prepare()")
			_start_capture()
		elif now - _started_at > LOAD_TIMEOUT_MS:
			_fail("The player page did not load.")
		return
	if _ready_deadline > 0:
		_coordinate(now)
	if _holding:
		status = "Loaded. Waiting for everyone..." if _prepared else "Loading the video for a shared start..."
		return
	if now < _next_update:
		return
	_next_update = now + 200
	var visible := _nearest_visible_distance() < MAX_DISTANCE
	if visible != _visible:
		_visible = visible
		_stream.set_process(visible)
	_update_volume()
	if _stream.frame_count > 1:
		status = "YouTube on the TV model: %.1f fps. Ctrl+Shift+P plays or pauses." % [
			(_stream.frame_count - 1) * 1000.0 / maxf(1.0, now - _first_frame_at)]


func _update_volume() -> void:
	var volume := TVDiscovery.volume_percent(_screens, _user_volume)
	if volume != _volume:
		_volume = volume
		_webview.call("eval", "window.roadMedia && window.roadMedia.setVolume(%d)" % volume)
func _command(function: String, arguments: Array = []) -> void:
	var message := JSON.stringify({"event": "command", "func": function, "args": arguments})
	_webview.call("eval", "document.querySelector('iframe')?.contentWindow.postMessage(%s, 'https://www.youtube.com')" % JSON.stringify(message))


# Distance to the closest TV screen the camera can see, or INF.
func _nearest_visible_distance() -> float:
	var nearest := INF
	for screen in _screens:
		if not is_instance_valid(screen) or not screen.is_visible_in_tree():
			continue
		var camera := screen.get_viewport().get_camera_3d()
		if not camera:
			continue
		var center := screen.global_transform * screen.get_aabb().get_center()
		var facing := screen.global_transform.basis.z.dot(camera.global_position - center) > 0.0
		if facing and camera.is_position_in_frustum(center):
			nearest = minf(nearest, camera.global_position.distance_to(center))
	return nearest


func _start_capture() -> void:
	_stream = CaptureStream.new()
	_stream.process_mode = Node.PROCESS_MODE_ALWAYS
	_stream.interval_ms = 0
	add_child(_stream)
	_stream.frame_ready.connect(_on_frame)
	_stream.capture_failed.connect(_fail)
	var error: String = _stream.start(_webview)
	if not error.is_empty():
		_fail(error)


func _on_frame(texture: ImageTexture) -> void:
	if is_instance_valid(_display):
		return
	_first_frame_at = Time.get_ticks_msec()
	_display = TVTestDisplay.new()
	add_child(_display)
	var screens: Array[MeshInstance3D] = []
	for screen in _screens:
		if is_instance_valid(screen):
			screens.append(screen)
	var error: String = _display.show_texture(screens, texture)
	if not error.is_empty():
		_fail(error)


func _fail(message: String) -> void:
	stop()
	status = message
	push_warning("RoadMedia TV model: " + message)
