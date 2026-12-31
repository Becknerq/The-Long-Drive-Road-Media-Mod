extends SceneTree

const YouTubeLink := preload("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_link.gd")
const SharedSelection := preload("res://mods-unpacked/RoadMedia-SharedPlayer/shared_selection.gd")
const ModMain := preload("res://mods-unpacked/RoadMedia-SharedPlayer/mod_main.gd")
const YouTubePlayer := preload("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_player.gd")
const TVDiscovery := preload("res://mods-unpacked/RoadMedia-SharedPlayer/tv_discovery.gd")
const TVTestDisplay := preload("res://mods-unpacked/RoadMedia-SharedPlayer/tv_test_display.gd")
const FIRST := "Abc_def-123"
const SECOND := "abcdefghijk"

var host_api: MultiplayerAPI
var client_api: MultiplayerAPI
var host_selection: Node
var client_selection: Node
var seen: Array[String] = []


class BackgroundPlayer extends Control:
	func is_game_foreground() -> bool:
		return false


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if host_api:
		host_api.poll()
	if client_api:
		client_api.poll()
	return false


func _run() -> void:
	if not _test_links():
		return
	if not _test_player_requirements():
		return
	if not _test_tv_discovery():
		return
	if not _test_tv_test_display():
		return
	if not await _test_overlay():
		return
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_valid_int():
		_fail("Expected a UDP port.")
		return
	var host_peer := ENetMultiplayerPeer.new()
	host_peer.set_bind_ip("127.0.0.1")
	var error := host_peer.create_server(int(args[0]), 2)
	if error != OK:
		_fail("Could not start host: %s" % error_string(error))
		return
	var host_root := Node.new()
	host_root.name = "Host"
	root.add_child(host_root)
	host_api = MultiplayerAPI.create_default_interface()
	host_api.multiplayer_peer = host_peer
	set_multiplayer(host_api, host_root.get_path())
	host_selection = SharedSelection.new()
	host_selection.name = "SharedSelection"
	host_root.add_child(host_selection)
	if not host_selection.select_url("https://youtu.be/" + FIRST).is_empty():
		_fail("Host could not set initial selection.")
		return

	var client_root := Node.new()
	client_root.name = "Client"
	root.add_child(client_root)
	client_api = MultiplayerAPI.create_default_interface()
	set_multiplayer(client_api, client_root.get_path())
	client_selection = SharedSelection.new()
	client_selection.name = "SharedSelection"
	client_root.add_child(client_selection)
	client_selection.selection_changed.connect(_record)
	client_api.connection_failed.connect(func() -> void: _fail("Connection failed."))
	var client_peer := ENetMultiplayerPeer.new()
	error = client_peer.create_client("127.0.0.1", int(args[0]))
	if error != OK:
		_fail("Could not start client: %s" % error_string(error))
		return
	client_api.multiplayer_peer = client_peer
	create_timer(12.0).timeout.connect(func() -> void: _fail("Timed out: %s" % str(seen)))


func _test_links() -> bool:
	var valid := {
		"https://youtu.be/" + FIRST: FIRST,
		"https://www.youtube.com/watch?x=1&v=" + FIRST + "&t=10": FIRST,
		"https://m.youtube.com/shorts/" + SECOND + "?feature=share": SECOND,
		"https://www.youtube.com/live/" + FIRST + "?si=abc": FIRST,
		"https://youtube.com/embed/" + FIRST + "#start": FIRST,
	}
	for url: String in valid:
		if YouTubeLink.video_id_from_url(url) != valid[url]:
			_fail("Valid link rejected: " + url)
			return false
	for url: String in [
		"", FIRST, "http://youtu.be/" + FIRST,
		"https://youtube.com.evil.example/watch?v=" + FIRST,
		"https://youtube.com@evil.example/watch?v=" + FIRST,
		"https://youtube.com/watch?v=short",
		"https://youtube.com/watch?v=" + FIRST + "&v=" + SECOND,
		"https://youtube.com/watch?v=&v=" + SECOND,
		"https://youtu.be/" + FIRST + "/extra",
	]:
		if not YouTubeLink.video_id_from_url(url).is_empty():
			_fail("Invalid link accepted: " + url)
			return false
	print("URL validation passed")
	return true


func _test_player_requirements() -> bool:
	for id: String in ["roadmedia.app", "RoadMedia-Player.123456", "The-Long-Drive.1017180"]:
		if not YouTubePlayer.is_valid_app_id(id):
			_fail("Valid app ID rejected: " + id)
			return false
	for id: String in ["", "ab", ".roadmedia", "roadmedia..app", "https://roadmedia.app", "a b"]:
		if YouTubePlayer.is_valid_app_id(id):
			_fail("Invalid app ID accepted: " + id)
			return false
	for address: String in ["road-media.surge.sh", "https://road-media.surge.sh/", "ROAD-MEDIA.SURGE.SH"]:
		if YouTubePlayer.surge_origin(address) != "https://road-media.surge.sh":
			_fail("Valid Surge address rejected: " + address)
			return false
	for address: String in [
		"", "http://road-media.surge.sh", "https://road-media.surge.sh.evil.example",
		"https://road-media.surge.sh@evil.example", "https://road-media.surge.sh/path",
		"bad-.surge.sh", "https://road-media.surge.sh/#v=abcdefghijk",
	]:
		if not YouTubePlayer.surge_origin(address).is_empty():
			_fail("Invalid Surge address accepted: " + address)
			return false
	var parent := Control.new()
	if YouTubePlayer.open_player(parent, FIRST, "").is_empty():
		_fail("Player opened without an app ID.")
		return false
	if YouTubePlayer.open_player(parent, FIRST, "roadmedia.app").is_empty():
		_fail("Player opened in headless mode.")
		return false
	if YouTubePlayer.open_player(parent, FIRST, "", Callable(), "road-media.surge.sh") != "The player is unavailable in headless mode.":
		_fail("Valid hosted player was not accepted before the headless check.")
		return false
	if YouTubePlayer.open_player(parent, FIRST, "", Callable(), "https://evil.example").find("surge.sh") < 0:
		_fail("Invalid hosted player address was not rejected.")
		return false
	parent.free()
	print("Player requirements passed")
	return true


func _test_tv_discovery() -> bool:
	var scene_root := Node.new()
	var tv := Node3D.new()
	tv.scene_file_path = TVDiscovery.TV_SCENE
	scene_root.add_child(tv)
	var model := Node3D.new()
	model.name = "ujtv"
	tv.add_child(model)
	var screen := MeshInstance3D.new()
	screen.name = "Kepernyo"
	model.add_child(screen)
	var unrelated := Node3D.new()
	scene_root.add_child(unrelated)
	var fake_model := Node3D.new()
	fake_model.name = "ujtv"
	unrelated.add_child(fake_model)
	var fake_screen := MeshInstance3D.new()
	fake_screen.name = "Kepernyo"
	fake_model.add_child(fake_screen)
	var broken_tv := Node3D.new()
	broken_tv.scene_file_path = TVDiscovery.TV_SCENE
	scene_root.add_child(broken_tv)
	var screens := TVDiscovery.find_screens(scene_root)
	if screens.size() != 1 or screens[0] != screen:
		scene_root.free()
		_fail("TV discovery did not identify only intact matching screens.")
		return false
	scene_root.free()
	print("TV discovery passed")
	return true


func _test_tv_test_display() -> bool:
	var controller := TVTestDisplay.new()
	root.add_child(controller)
	var screen := MeshInstance3D.new()
	root.add_child(screen)
	var original := StandardMaterial3D.new()
	screen.material_override = original
	var no_screens: Array[MeshInstance3D] = []
	if controller.start(no_screens).is_empty():
		_fail("The TV test accepted an empty screen list.")
		return false
	var screens: Array[MeshInstance3D] = [screen]
	var error: String = controller.start(screens)
	if not error.is_empty() or not controller.is_active() or screen.material_override == original:
		_fail("The TV test did not start: " + error)
		return false
	if controller.start(screens).is_empty():
		_fail("A second TV test was allowed to start.")
		return false
	controller.stop()
	if controller.is_active() or screen.material_override != original:
		_fail("Stopping the TV test did not restore the previous material.")
		return false
	error = controller.start(screens)
	if not error.is_empty():
		_fail("The TV test could not restart: " + error)
		return false
	var replacement := StandardMaterial3D.new()
	screen.material_override = replacement
	controller.free()
	if screen.material_override != replacement:
		_fail("TV test cleanup overwrote another material change.")
		return false
	screen.free()
	print("TV test display lifecycle passed")
	return true


func _test_overlay() -> bool:
	var mod := ModMain.new()
	root.add_child(mod)
	mod._open_window()
	if not is_instance_valid(mod._window):
		_fail("Preview window did not open.")
		return false
	var error: String = mod._selection.select_url("https://youtu.be/" + FIRST)
	if not error.is_empty():
		_fail("Offline selection failed: " + error)
		return false
	var player_slot := mod._window.find_child("PlayerSlot", true, false) as Control
	player_slot.show()
	player_slot.add_child(BackgroundPlayer.new())
	error = mod._selection.select_url("https://youtu.be/" + SECOND)
	if not error.is_empty() or player_slot.visible or player_slot.get_child_count() != 0:
		_fail("Changing the shared selection did not close the player.")
		return false
	player_slot.show()
	player_slot.add_child(BackgroundPlayer.new())
	await create_timer(0.4).timeout
	if player_slot.visible or player_slot.get_child_count() != 0:
		_fail("Losing foreground focus did not close the player.")
		return false
	mod._window.queue_free()
	mod.queue_free()
	print("Preview window passed")
	return true


func _record(id: String) -> void:
	seen.append(id)
	if client_selection.select_url("https://youtu.be/" + SECOND).is_empty():
		_fail("Client was allowed to change the selection.")
		return
	if id == FIRST:
		_select_second.call_deferred()
	elif id == SECOND:
		if FIRST not in seen:
			_fail("Client missed the host's initial selection.")
			return
		print("Multiplayer synchronization passed")
		quit(0)


func _select_second() -> void:
	var error: String = host_selection.select_url("https://youtu.be/" + SECOND)
	if not error.is_empty():
		_fail(error)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
