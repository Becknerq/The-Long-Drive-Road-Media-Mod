extends SceneTree

const YouTubeLink := preload("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_link.gd")
const SharedSelection := preload("res://mods-unpacked/RoadMedia-SharedPlayer/shared_selection.gd")
const ModMain := preload("res://mods-unpacked/RoadMedia-SharedPlayer/mod_main.gd")
const YouTubePlayer := preload("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_player.gd")
const TVDiscovery := preload("res://mods-unpacked/RoadMedia-SharedPlayer/tv_discovery.gd")
const TVTestDisplay := preload("res://mods-unpacked/RoadMedia-SharedPlayer/tv_test_display.gd")
const RadioDirectory := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_directory.gd")
const RadioBrowser := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_browser.gd")
const RadioMap := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_map.gd")
const VolumeSettings := preload("res://mods-unpacked/RoadMedia-SharedPlayer/volume_settings.gd")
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


class FakeMapController extends Node:
	signal status_changed(text: String)
	var local_id := ""
	var shared_id := ""

	func play_local(id: String) -> String:
		local_id = id
		return ""

	func play_shared(id: String) -> String:
		shared_id = id
		return ""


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
	if not _test_radio_directory():
		return
	if not _test_radio_map():
		return
	if not _test_tv_discovery():
		return
	if not _test_tv_volume() or not _test_volume_settings():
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


func _test_radio_directory() -> bool:
	var servers := RadioDirectory.parse_servers([
		{"name": "FI1.api.radio-browser.info"},
		{"name": "fi1.api.radio-browser.info"},
		{"name": "bad.api.radio-browser.info.evil.example"},
		{"name": 123},
	])
	if servers != ["fi1.api.radio-browser.info"]:
		_fail("Radio directory server validation failed: " + str(servers))
		return false
	var stations := RadioDirectory.parse_stations([
		{"name": " Example ", "stationuuid": "01234567-89ab-cdef-0123-456789abcdef", "countrycode": "US"},
		{"name": "Bad", "stationuuid": "not-a-uuid"},
		{"name": "", "stationuuid": "01234567-89ab-cdef-0123-456789abcdef"},
	])
	if stations.size() != 1 or stations[0]["name"] != "Example" or stations[0]["country"] != "US":
		_fail("Radio station validation failed: " + str(stations))
		return false
	var browser := RadioBrowser.new()
	root.add_child(browser)
	if browser._directory == null or browser._results == null:
		_fail("Radio browser did not initialize.")
		return false
	browser.queue_free()
	print("Radio browser validation passed")
	return true


func _test_radio_map() -> bool:
	var id := "01234567-89ab-cdef-0123-456789abcdef"
	var data := [
		{"stationuuid": id, "name": "Located", "countrycode": "US", "geo_lat": 0.0, "geo_long": -73.5},
		{"stationuuid": "01234567-89ab-cdef-0123-456789abcdee", "name": "Missing", "geo_lat": null, "geo_long": 2},
		{"stationuuid": "01234567-89ab-cdef-0123-456789abcded", "name": "Invalid", "geo_lat": 91, "geo_long": 2},
	]
	var stations := RadioDirectory.parse_stations(data, 1000, true)
	if stations.size() != 1 or stations[0]["lat"] != 0.0 or stations[0]["lon"] != -73.5:
		_fail("Map station coordinates were not validated.")
		return false
	var directory := RadioDirectory.new()
	if directory.search_map("", "USA").is_empty() or directory.search_map("", "1!").is_empty():
		_fail("Invalid map country filters were accepted.")
		return false
	directory.free()
	var map := RadioMap.new()
	var controller := FakeMapController.new()
	map.controller = controller
	map._selected = Label.new()
	map._status = Label.new()
	map._stations[id] = stations[0]
	map._on_map_message(JSON.stringify({"roadmedia_map": "select", "id": "not-a-station"}))
	if not map._selected_id.is_empty():
		_fail("Map accepted a station outside the current results.")
		return false
	map._on_map_message(JSON.stringify({"roadmedia_map": "select", "id": id}))
	map._play(false)
	map._play(true)
	if controller.local_id != id or controller.shared_id != id or map._selected.text != "Located (US)":
		_fail("Map station selection did not reach local and shared radio playback.")
		return false
	map._selected.free()
	map._status.free()
	map.free()
	controller.free()
	print("Radio map station selection passed")
	return true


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


func _test_tv_volume() -> bool:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.make_current()
	var screen := MeshInstance3D.new()
	screen.mesh = QuadMesh.new()
	screen.position = Vector3(0, 0, -10)
	viewport.add_child(screen)
	var screens: Array[MeshInstance3D] = [screen]
	if TVDiscovery.volume_percent(screens, 1.0) != 20:
		_fail("TV volume did not fade with distance.")
		return false
	camera.rotation.y = PI
	if TVDiscovery.volume_percent(screens, 0.5) != 10:
		_fail("TV volume did not honor the slider while looking away.")
		return false
	screen.position.z = -15
	if TVDiscovery.volume_percent(screens, 1.0) != 0:
		_fail("TV audio was not muted out of range.")
		return false
	viewport.queue_free()
	print("TV distance and volume passed")
	return true


func _test_volume_settings() -> bool:
	var path := "user://roadmedia_test_volume.cfg"
	var settings := VolumeSettings.new()
	if not settings.load_settings(path).is_empty() or settings.video != 1.0 or settings.radio != 1.0:
		_fail("Default volume settings were not 100%.")
		return false
	settings.video = 0.35
	settings.radio = 0.0
	if not settings.save_settings(path).is_empty():
		_fail("Volume settings could not be saved.")
		return false
	var restored := VolumeSettings.new()
	if not restored.load_settings(path).is_empty() or not is_equal_approx(restored.video, 0.35) or restored.radio != 0.0:
		_fail("Volume settings did not persist independently.")
		return false
	var invalid := ConfigFile.new()
	invalid.set_value("volume", "video", "invalid")
	if invalid.save(path) != OK:
		_fail("Could not create an invalid settings fixture.")
		return false
	var broken := VolumeSettings.new()
	if broken.load_settings(path).is_empty() or broken.save_settings(path).is_empty():
		_fail("Invalid volume settings were not reported and protected from overwrite.")
		return false
	print("Volume settings persistence passed")
	return true


func _test_overlay() -> bool:
	var mod := ModMain.new()
	root.add_child(mod)
	mod._open_window()
	if not is_instance_valid(mod._window):
		_fail("Preview window did not open.")
		return false
	var tv_slider := mod._window.find_child("TVvolumeSlider", true, false) as HSlider
	var radio_slider := mod._window.find_child("RadiovolumeSlider", true, false) as HSlider
	if not tv_slider or not radio_slider:
		_fail("TV or radio volume control is missing.")
		return false
	tv_slider.value = 25
	radio_slider.value = 70
	var saved := VolumeSettings.new()
	if not saved.load_settings().is_empty() or not is_equal_approx(saved.video, 0.25) \
			or not is_equal_approx(saved.radio, 0.7) \
			or not is_equal_approx(mod._tv_youtube._user_volume, 0.25) \
			or not is_equal_approx(mod._radio._user_volume, 0.7):
		_fail("Volume sliders did not update players and saved settings.")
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
	var radio_button := mod._window.find_child("InternetRadioButton", true, false) as Button
	if not radio_button:
		_fail("Radio browser button is missing.")
		return false
	radio_button.pressed.emit()
	if not is_instance_valid(mod._radio_browser) or mod._radio_browser.controller != mod._radio:
		_fail("Radio browser did not open with its playback controller.")
		return false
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
