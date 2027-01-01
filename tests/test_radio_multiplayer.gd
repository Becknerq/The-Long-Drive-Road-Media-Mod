extends SceneTree

const RadioController := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_controller.gd")
const FIRST := "01234567-89ab-cdef-0123-456789abcdef"
const SECOND := "01234567-89ab-cdef-0123-456789abcdee"

var host_api: MultiplayerAPI
var client_api: MultiplayerAPI


class FakeController extends RadioController:
	func _select(id: String, mode: String) -> void:
		_station_id = id
		_mode = mode

	func _stop_current() -> void:
		_station_id = ""
		_mode = ""


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if host_api:
		host_api.poll()
	if client_api:
		client_api.poll()
	return false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_valid_int():
		_fail("Expected a UDP port.")
		return
	var branches: Array[Node] = []
	var players: Array[Node] = []
	for side in ["host", "client"]:
		var branch := Node.new()
		branch.name = side
		root.add_child(branch)
		var api := MultiplayerAPI.create_default_interface()
		set_multiplayer(api, branch.get_path())
		var peer := ENetMultiplayerPeer.new()
		var err := peer.create_server(int(args[0]), 2) if side == "host" else peer.create_client("127.0.0.1", int(args[0]))
		if err != OK:
			_fail("Could not create peer: " + error_string(err))
			return
		api.multiplayer_peer = peer
		if side == "host":
			host_api = api
		else:
			client_api = api
		var player := FakeController.new()
		player.name = "RadioController"
		branch.add_child(player)
		branches.append(branch)
		players.append(player)
		if side == "host":
			player.play_shared(SECOND)
	await create_timer(0.7).timeout
	if players[1]._station_id != SECOND or players[1]._mode != "shared":
		_fail("Late joiner did not receive the current station.")
		return
	if not players[0].play_shared(FIRST).is_empty():
		_fail("Host could not share a station.")
		return
	await create_timer(0.5).timeout
	if players[1]._station_id != FIRST or players[1]._mode != "shared":
		_fail("Shared station did not reach client.")
		return
	if players[1].play_shared(SECOND).is_empty():
		_fail("Client was allowed to control the shared station.")
		return
	players[1].play_local(SECOND)
	if players[1]._station_id != SECOND or players[1]._mode != "local":
		_fail("Client could not override playback locally.")
		return
	players[0].stop_shared()
	await create_timer(0.5).timeout
	if players[1]._station_id != SECOND or players[1]._mode != "local":
		_fail("Stopping shared playback interrupted a local station.")
		return
	players[0].play_shared(FIRST)
	await create_timer(0.5).timeout
	if players[1]._station_id != FIRST or players[1]._mode != "shared":
		_fail("New shared selection did not override local playback.")
		return
	players[1].stop_here()
	if players[0]._station_id != FIRST:
		_fail("Stopping locally stopped the host.")
		return
	print("Radio multiplayer selection passed.")
	for branch in branches:
		branch.queue_free()
	quit()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
