extends Node

# Places the visible YouTube player over a TV screen. The video is never copied.

const YouTubePlayer := preload("youtube_player.gd")
const TVDiscovery := preload("tv_discovery.gd")
const SCREEN_CORNERS: Array[Vector3] = [
	Vector3(-0.309106, -0.17232, 0.235), Vector3(0.161911, -0.17232, 0.235),
	Vector3(-0.309106, 0.17232, 0.235), Vector3(0.161911, 0.17232, 0.235),
]
const MIN_PLAYER_SIZE := 200.0
const MIN_FACING := 0.75
const RESCAN_MS := 2000
const PAGE_SCRIPT := """(() => {
	const frame = document.querySelector('iframe');
	if (!frame || window.roadMedia) return;
	const player = window.roadMedia = {state: -1, time: 0, resume: false, volume: 100};
	const origin = 'https://www.youtube.com';
	const send = (data) => frame.contentWindow.postMessage(JSON.stringify(data), origin);
	const command = (func, args = []) => send({event: 'command', func, args});
	window.addEventListener('message', (event) => {
		if (event.origin !== origin || event.source !== frame.contentWindow) return;
		let data;
		try { data = JSON.parse(event.data); } catch { return; }
		if (data.info && typeof data.info.playerState === 'number') player.state = data.info.playerState;
		if (data.info && typeof data.info.currentTime === 'number') player.time = data.info.currentTime;
		if (data.event === 'onReady') command('setVolume', [player.volume]);
	});
	player.hide = () => {
		player.resume = player.resume || player.state === 1 || player.state === 3;
		command('pauseVideo');
	};
	player.show = () => {
		if (player.resume) command('playVideo');
		player.resume = false;
	};
	player.setVolume = (volume) => {
		player.volume = Math.max(0, Math.min(100, volume));
		command('setVolume', [player.volume]);
	};
	frame.addEventListener('load', () => {
		send({event: 'listening', id: 1, channel: 'widget'});
		command('setVolume', [player.volume]);
	});
	const url = new URL(frame.src);
	url.searchParams.set('enablejsapi', '1');
	url.searchParams.set('origin', location.origin);
	frame.src = url.href;
})();"""

# The Road Media menu; the player is hidden while it is open.
var menu: Node

var _selection: Node
var _host := ""
var _video_id := ""
var _layer: CanvasLayer
var _player: Control
var _hint: Label
var _back: Button
var _screens: Array[MeshInstance3D] = []
var _screen: MeshInstance3D
var _next_scan := 0
var _shown := false
var _controls := false
var _suspended := false
var _user_volume := 1.0
var _volume := -1
var _next_volume_update := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func is_active() -> bool:
	return is_instance_valid(_layer)


func is_shown() -> bool:
	return _shown


func set_user_volume(value: float) -> void:
	_user_volume = clampf(value, 0.0, 1.0)
	_volume = -1
	_next_volume_update = 0


func start(selection: Node, host: String) -> String:
	if is_active():
		return "YouTube is already set up for the TV."
	if YouTubePlayer.surge_origin(host).is_empty():
		return "Enter your surge.sh address to use YouTube on the TV."
	if selection.video_id.is_empty():
		return "Choose a shared video first."
	_screens = TVDiscovery.find_screens(get_tree().root)
	if _screens.is_empty():
		return "No supported TVs found. Load a TV first."
	_selection = selection
	_host = host
	_layer = CanvasLayer.new()
	_layer.layer = 111
	add_child(_layer)
	_hint = Label.new()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_layer.add_child(_hint)
	_back = Button.new()
	_back.text = "Back to game (Ctrl+Shift+U)"
	_back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 32)
	_back.pressed.connect(set_controls.bind(false))
	_back.hide()
	_layer.add_child(_back)
	var error := _create_player()
	if not error.is_empty():
		stop()
		return error
	set_process(true)
	return ""


func stop() -> void:
	set_process(false)
	set_controls(false)
	_remove_player()
	if is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	_screens.clear()
	_screen = null


# Frees the mouse so the player's own controls can be clicked.
func set_controls(enabled: bool) -> void:
	if enabled == _controls or (enabled and not _shown):
		return
	_controls = enabled
	var core := get_node_or_null("/root/Core")
	if core and core.has_method("request_free_mouse"):
		core.call("request_free_mouse" if enabled else "release_free_mouse", self)
	if is_instance_valid(_player):
		_player.call("set_input_enabled", enabled)
		if not enabled:
			_player.call("focus_parent")
	if is_instance_valid(_back):
		_back.visible = enabled


# The screen's bounds in window pixels, or an empty rect if it is not facing the camera.
static func screen_rect(screen: MeshInstance3D) -> Rect2:
	if not is_instance_valid(screen) or not screen.is_visible_in_tree():
		return Rect2()
	var viewport := screen.get_viewport()
	var camera := viewport.get_camera_3d()
	if not camera:
		return Rect2()
	var center := Vector3.ZERO
	for corner in SCREEN_CORNERS:
		center += screen.global_transform * corner / SCREEN_CORNERS.size()
	var normal := screen.global_transform.basis.z.normalized()
	if normal.dot((camera.global_position - center).normalized()) < MIN_FACING:
		return Rect2()
	var to_window := viewport.get_final_transform()
	if viewport is SubViewport:
		var container := viewport.get_parent() as SubViewportContainer
		if not container:
			return Rect2()
		to_window = container.get_viewport().get_final_transform() * container.get_global_transform_with_canvas()
		if container.stretch:
			to_window = to_window.scaled_local(container.size / Vector2(viewport.size))
	var rect := Rect2()
	for index in SCREEN_CORNERS.size():
		var point := screen.global_transform * SCREEN_CORNERS[index]
		if camera.is_position_behind(point):
			return Rect2()
		var pixel := to_window * camera.unproject_position(point)
		rect = Rect2(pixel, Vector2.ZERO) if index == 0 else rect.expand(pixel)
	return Rect2(rect.position.round(), rect.size.round())


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_active() or not key or not key.pressed or key.echo:
		return
	if not key.ctrl_pressed or not key.shift_pressed or key.physical_keycode != KEY_U:
		return
	get_viewport().set_input_as_handled()
	set_controls(not _controls)


func _exit_tree() -> void:
	stop()


func _create_player() -> String:
	_video_id = _selection.video_id
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(holder)
	# Separate browser data: WebView2 cannot share it between different autoplay settings.
	var error := YouTubePlayer.open_player(holder, _video_id, "", Callable(), _host, {
		"focused_when_created": false,
		"autoplay": true,
		"data_directory": "user://roadmedia/tv_webview",
	})
	if not error.is_empty():
		holder.queue_free()
		return error
	_player = holder.get_child(0)
	_player.custom_minimum_size = Vector2.ZERO
	_player.call("set_webview_visible", false)
	_player.call("set_input_enabled", false)
	var player := _player
	_player.connect("page_load_finished", func(_url: String) -> void:
		player.call("eval", PAGE_SCRIPT)
		player.call("eval", "window.roadMedia && window.roadMedia.setVolume(%d)" %
			TVDiscovery.volume_percent(_screens, _user_volume))
		if _suspended:
			player.call("eval", "window.roadMedia && window.roadMedia.hide()"))
	_shown = false
	_suspended = false
	_volume = -1
	_next_volume_update = 0
	return ""


func _remove_player() -> void:
	if is_instance_valid(_player):
		_player.get_parent().queue_free()
	_player = null
	_shown = false


func _process(_delta: float) -> void:
	if _selection.video_id != _video_id:
		set_controls(false)
		_remove_player()
		if _selection.video_id.is_empty():
			stop()
			return
		var error := _create_player()
		if not error.is_empty():
			push_warning("RoadMedia TV: " + error)
			stop()
			return

	var playing := not is_instance_valid(menu) and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE \
		and Input.mouse_mode != Input.MOUSE_MODE_CONFINED
	var usable: bool = (playing or (_controls and not is_instance_valid(menu))) \
		and _player.call("is_game_foreground")
	var rect := _find_rect()
	var now := Time.get_ticks_msec()
	if now >= _next_volume_update:
		_next_volume_update = now + 250
		var volume := TVDiscovery.volume_percent(_screens, _user_volume)
		if volume != _volume:
			_volume = volume
			_player.call("eval", "window.roadMedia && window.roadMedia.setVolume(%d)" % volume)
	var suspend := not usable
	if suspend != _suspended:
		_suspended = suspend
		_player.call("eval", "window.roadMedia && window.roadMedia.%s()" % ("hide" if suspend else "show"))
	var window := Rect2(Vector2.ZERO, Vector2(get_window().size))
	var minimum := MIN_PLAYER_SIZE * maxf(1.0, DisplayServer.screen_get_dpi() / 96.0)
	var fits := window.encloses(rect) and rect.size.x >= minimum and rect.size.y >= minimum
	_hint.text = "Move closer to the TV to watch YouTube" if usable and rect.has_area() and not fits else ""

	if usable and rect.has_area() and fits:
		_place(rect)
		if not _shown:
			_shown = true
			_player.call("set_webview_visible", true)
	elif _shown:
		set_controls(false)
		_shown = false
		_player.call("set_webview_visible", false)
		_player.call("focus_parent")


# Keeps the current TV while it is in view, otherwise picks the largest one.
func _find_rect() -> Rect2:
	var best := screen_rect(_screen)
	if best.has_area():
		return best
	_screen = null
	var missing := true
	for screen in _screens:
		if not is_instance_valid(screen):
			continue
		missing = false
		var rect := screen_rect(screen)
		if rect.get_area() > best.get_area():
			best = rect
			_screen = screen
	if (missing or not best.has_area()) and Time.get_ticks_msec() >= _next_scan:
		_next_scan = Time.get_ticks_msec() + RESCAN_MS
		_screens = TVDiscovery.find_screens(get_tree().root)
	return best


func _place(rect: Rect2) -> void:
	# The native window is positioned from the control's screen position in window pixels.
	var target := rect.position - (_player.get_screen_position() - _player.position)
	if _player.position == target and _player.size == rect.size:
		return
	_player.position = target
	_player.size = rect.size
	_player.call("resize")
