extends Node

signal status_changed(text: String)

const Directory := preload("radio_directory.gd")
const Stream := preload("radio_stream.gd")
const RADIO_SCRIPT := "res://addons/tld_items/tld_radio.gd"
const MAX_DISTANCE := 15.0
const FULL_VOLUME_DISTANCE := 2.0

var status := ""
var _stream: Node
var _directory: Node
var _station_id := ""
var _mode := ""
var _shared_id := ""
var _radio: Node3D
var _muted_players := {}
var _bus_name := ""
var _next_scan := 0
var _next_update := 0
var _radio_state := ""
var _user_volume := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 10000
	_stream = Stream.new()
	add_child(_stream)
	_stream.state_changed.connect(_set_status)
	_stream.failed.connect(_on_stream_failed)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.server_disconnected.connect(_on_disconnected)


func can_share() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func set_user_volume(value: float) -> void:
	_user_volume = clampf(value, 0.0, 1.0)
	_next_update = 0


func play_local(id: String) -> String:
	if not Directory.is_station_id(id):
		return "Select a valid station first."
	_select(id.to_lower(), "local")
	return ""


func play_shared(id: String) -> String:
	if not can_share():
		return "Only the host can choose a station for everyone."
	if not Directory.is_station_id(id):
		return "Select a valid station first."
	_shared_id = id.to_lower()
	_select(_shared_id, "shared")
	if multiplayer.has_multiplayer_peer():
		_receive_shared.rpc(_shared_id)
	return ""


func stop_here() -> void:
	_stop_current()
	_set_status("Radio stopped here.")


func stop_shared() -> String:
	if not can_share():
		return "Only the host can stop the shared station."
	_shared_id = ""
	if _mode == "shared":
		_stop_current()
	if multiplayer.has_multiplayer_peer():
		_receive_shared.rpc("")
	_set_status("Shared station stopped.")
	return ""


func _select(id: String, mode: String) -> void:
	_stop_current()
	_station_id = id
	_mode = mode
	_directory = Directory.new()
	add_child(_directory)
	_directory.lookup_finished.connect(_on_lookup)
	var error: String = _directory.lookup(id)
	if not error.is_empty():
		_set_status(error)
		_stop_current()
		return
	_set_status("Finding station...")


func _on_lookup(station: Dictionary, error: String) -> void:
	if is_instance_valid(_directory):
		_directory.queue_free()
	_directory = null
	if not error.is_empty():
		_set_status(error)
		_stop_current()
		return
	if station.get("id", "") != _station_id:
		_set_status("The directory returned the wrong station.")
		_stop_current()
		return
	var result: String = _stream.start(station["url"], station["codec"])
	if not result.is_empty():
		_set_status(result)
		_stop_current()
		return
	_set_status("Connecting to %s. Turn on a nearby radio." % station["name"])
	_next_scan = 0
	_next_update = 0


func _stop_current() -> void:
	if is_instance_valid(_directory):
		if _directory.lookup_finished.is_connected(_on_lookup):
			_directory.lookup_finished.disconnect(_on_lookup)
		_directory.queue_free()
	_directory = null
	if is_instance_valid(_stream):
		_stream.stop()
	_release_radio()
	_station_id = ""
	_mode = ""
	_radio_state = ""


func _on_connected() -> void:
	if _mode == "shared":
		_stop_current()
	_request_shared.rpc_id(1)


func _on_disconnected() -> void:
	if _mode == "shared":
		_stop_current()
		_set_status("Shared radio stopped: disconnected from host.")


@rpc("any_peer", "call_remote", "reliable")
func _request_shared() -> void:
	if multiplayer.is_server():
		var sender := multiplayer.get_remote_sender_id()
		if sender > 1:
			_receive_shared.rpc_id(sender, _shared_id)


@rpc("authority", "call_remote", "reliable")
func _receive_shared(id: String) -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1:
		return
	if id.is_empty():
		if _mode == "shared":
			_stop_current()
			_set_status("The host stopped the shared station.")
		return
	if not Directory.is_station_id(id):
		push_warning("RoadMedia: rejected an invalid shared radio station.")
		return
	_select(id.to_lower(), "shared")


func _process(_delta: float) -> void:
	if _station_id.is_empty() or not is_instance_valid(_stream) or not _stream.is_active():
		return
	if not _stream.is_playing():
		_release_radio()
		return
	var now := Time.get_ticks_msec()
	if now < _next_update:
		return
	_next_update = now + 250
	if now >= _next_scan:
		_next_scan = now + 1000
		var nearest: Node3D
		var nearest_distance := MAX_DISTANCE
		var pending: Array[Node] = [get_tree().root]
		while not pending.is_empty():
			var node: Node = pending.pop_back()
			if node is Node3D:
				var script: Variant = node.get_script()
				if script is Script and script.resource_path == RADIO_SCRIPT:
					var candidate_camera := node.get_viewport().get_camera_3d()
					if candidate_camera:
						var candidate := candidate_camera.global_position.distance_to(node.global_position)
						if candidate < nearest_distance:
							nearest = node
							nearest_distance = candidate
			pending.append_array(node.get_children())
		if nearest != _radio:
			_release_radio()
			_radio = nearest
	if not is_instance_valid(_radio):
		_stream.set_volume(0.0)
		_set_radio_state("Station connected; no radio found within 15 m.")
		return
	var camera := _radio.get_viewport().get_camera_3d()
	if not camera:
		_release_radio()
		_stream.set_volume(0.0)
		_set_radio_state("Station connected; no radio camera found.")
		return
	var distance := camera.global_position.distance_to(_radio.global_position)
	if distance >= MAX_DISTANCE:
		_release_radio()
		_stream.set_volume(0.0)
		_set_radio_state("Station connected; no radio found within 15 m.")
		return
	if not _radio.has_method("_has_power") or not _radio.has_method("volume_gain"):
		_release_radio()
		_stream.set_volume(0.0)
		_set_radio_state("Station connected; this radio's controls are unsupported.")
		return
	_mute_game_radio()
	var gain := 0.0
	var powered: bool = _radio.get("on") == true and _radio.call("_has_power")
	if powered:
		var setting: int = _radio.get("volume")
		gain = clampf(float(_radio.call("volume_gain", setting)), 0.0, 1.0)
		gain *= minf(1.0, FULL_VOLUME_DISTANCE / maxf(distance, 0.01))
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		gain *= 0.0 if AudioServer.is_bus_mute(master) else AudioServer.get_bus_volume_linear(master)
	gain *= _user_volume
	_stream.set_volume(gain)
	if not powered:
		_set_radio_state("Station connected; turn on the nearby radio and check its power.")
	elif gain <= 0.0:
		_set_radio_state("Station connected; radio, Road Media, or master volume is muted.")
	else:
		_set_radio_state("Station playing through the nearby radio.")


func _mute_game_radio() -> void:
	if _bus_name.is_empty():
		_bus_name = "RoadMediaRadioMute%d" % get_instance_id()
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, _bus_name)
		AudioServer.set_bus_mute(index, true)
	for property in ["_ch", "_ch2", "_static"]:
		var player: Variant = _radio.get(property)
		if not player is AudioStreamPlayer3D:
			continue
		if player.bus != _bus_name:
			_muted_players[player] = player.bus
			player.bus = _bus_name


func _release_radio() -> void:
	for player: Variant in _muted_players:
		if is_instance_valid(player) and player.bus == _bus_name:
			player.bus = _muted_players[player]
	_muted_players.clear()
	_radio = null


func _exit_tree() -> void:
	_stop_current()
	if not _bus_name.is_empty():
		var index := AudioServer.get_bus_index(_bus_name)
		if index >= 0:
			AudioServer.remove_bus(index)


func _set_status(text: String) -> void:
	status = text
	status_changed.emit(text)


func _set_radio_state(text: String) -> void:
	if _radio_state != text:
		_radio_state = text
		_set_status(text)


func _on_stream_failed(error: String) -> void:
	_stop_current()
	push_warning("RoadMedia radio: " + error)
