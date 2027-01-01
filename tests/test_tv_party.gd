extends SceneTree

# Live check of "Play for everyone" with a host and a client on localhost.
# Needs the internet; the optional third argument is another video ID.

const PORT := 24681
const BASE := "res://mods-unpacked/RoadMedia-SharedPlayer/"

var _positions := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the development package.")
		return
	var tv := Node3D.new()
	tv.scene_file_path = load(BASE + "tv_discovery.gd").TV_SCENE
	var group := Node3D.new()
	group.name = "ujtv"
	tv.add_child(group)
	var screen := MeshInstance3D.new()
	screen.name = "Kepernyo"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.471, 0.345)
	screen.mesh = quad
	screen.material_override = StandardMaterial3D.new()
	group.add_child(screen)
	root.add_child(tv)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 0.6)
	root.add_child(camera)

	var players: Array[Node] = []
	var selections: Array[Node] = []
	for side: String in ["Host", "Client"]:
		var branch := Node.new()
		branch.name = side
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var peer := ENetMultiplayerPeer.new()
		var error := peer.create_server(PORT, 2) if side == "Host" else peer.create_client("127.0.0.1", PORT)
		if error != OK:
			_fail("Could not create the local peer: " + error_string(error))
			return
		branch.multiplayer.multiplayer_peer = peer
		var selection: Node = load(BASE + "shared_selection.gd").new()
		selection.name = "SharedSelection"
		branch.add_child(selection)
		selections.append(selection)
		var player: Node = load(BASE + "tv_model_youtube.gd").new()
		player.name = "TVModelYouTube"
		branch.add_child(player)
		player.set_user_volume(0.25 if side == "Host" else 0.75)
		players.append(player)
	await create_timer(1.0).timeout

	var video := args[2] if args.size() > 2 else "M7lc1UVf-VE"
	var error: String = selections[0].select_url("https://youtu.be/" + video)
	if error.is_empty():
		error = players[0].play_for_everyone(selections[0], args[1])
	if not error.is_empty():
		_fail(error)
		return
	var deadline := Time.get_ticks_msec() + 45000
	while (players[0]._go_at == 0 or players[1]._go_at == 0) and Time.get_ticks_msec() < deadline:
		await process_frame
	if players[0]._go_at == 0 or players[1]._go_at == 0:
		_fail("Not every player was started: %s / %s" % [players[0].status, players[1].status])
		return
	if not players[0]._prepared or not players[1]._prepared:
		_fail("The start did not wait for both players to load.")
		return
	print("Signals %d ms apart." % absi(players[0]._go_at - players[1]._go_at))
	for index in 2:
		players[index]._webview.connect("ipc_message", _on_message.bind(index))
	await create_timer(6.0).timeout
	for player in players:
		player._webview.call("eval", "window.ipc.postMessage(JSON.stringify({probe: window.roadMedia.time + (Date.now() - window.roadMedia.timeAt) / 1000, state: window.roadMedia.state, volume: window.roadMedia.volume}))")
	await create_timer(1.0).timeout
	if _positions.size() != 2 or _positions[0].state != 1 or _positions[1].state != 1:
		_fail("Both videos should be playing: " + str(_positions))
		return
	if _positions[0].volume != 25 or _positions[1].volume != 75:
		_fail("Shared playback did not preserve each player's volume: " + str(_positions))
		return
	var gap := absf(_positions[0].probe - _positions[1].probe)
	print("Positions: host %.2f s, client %.2f s, gap %.2f s." % [_positions[0].probe, _positions[1].probe, gap])
	if gap > 1.0:
		_fail("The videos did not start together.")
		return
	for player in players:
		player.stop()
	print("Play for everyone test passed.")
	quit(0)


func _on_message(message: String, index: int) -> void:
	var data: Variant = JSON.parse_string(message)
	if data is Dictionary and data.has("probe"):
		_positions[index] = data


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
