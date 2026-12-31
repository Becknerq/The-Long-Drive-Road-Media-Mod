extends SceneTree

# Live check: needs the internet and a published player page.
# Optional third argument saves one frame for visual inspection; an optional
# fourth picks another video ID, such as a current livestream.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the development package.")
		return
	var discovery: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_discovery.gd")
	var tv := Node3D.new()
	tv.scene_file_path = discovery.TV_SCENE
	var group := Node3D.new()
	group.name = "ujtv"
	tv.add_child(group)
	var screen := MeshInstance3D.new()
	screen.name = "Kepernyo"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.471, 0.345)
	screen.mesh = quad
	var original := StandardMaterial3D.new()
	screen.material_override = original
	group.add_child(screen)
	root.add_child(tv)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 0.6)
	root.add_child(camera)

	var selection_script := GDScript.new()
	selection_script.source_code = "extends Node\nvar video_id := \"M7lc1UVf-VE\"\n"
	selection_script.reload()
	var selection: Node = selection_script.new()
	if args.size() == 4:
		selection.video_id = args[3]
	root.add_child(selection)
	var player: Node = load("res://mods-unpacked/RoadMedia-SharedPlayer/tv_model_youtube.gd").new()
	root.add_child(player)
	var error: String = player.start(selection, args[1])
	if not error.is_empty():
		_fail(error)
		return
	var deadline := Time.get_ticks_msec() + 25000
	while player.frame_count() < 2 and player.is_active() and Time.get_ticks_msec() < deadline:
		await process_frame
	if player.frame_count() < 2:
		_fail("No frames reached the TV: " + player.status)
		return
	await create_timer(5.0).timeout
	var texture: Texture2D = screen.material_override.albedo_texture
	var previous := texture.get_image()
	var first_count: int = player.frame_count()
	var changed := 0
	var last_count := first_count
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if player.frame_count() > last_count:
			last_count = player.frame_count()
			var image := texture.get_image()
			if image.get_data() != previous.get_data():
				changed += 1
				previous = image
	print("YouTube on TV mesh: %s, %d captures and %d changed pictures in 5 s." % [
		texture.get_size(), last_count - first_count, changed])
	if args.size() >= 3:
		previous.save_png(args[2])
	if changed < 20:
		_fail("The YouTube picture did not keep moving.")
		return

	camera.rotation.y = PI
	await create_timer(1.5).timeout
	var stopped_at: int = player.frame_count()
	await create_timer(1.0).timeout
	if player.frame_count() != stopped_at:
		_fail("Capture continued with no TV in view.")
		return
	camera.rotation.y = 0.0
	await create_timer(2.0).timeout
	if player.frame_count() <= stopped_at:
		_fail("Capture did not resume.")
		return
	player.stop()
	if screen.material_override != original:
		_fail("Stopping did not restore the TV screen.")
		return
	print("TV model YouTube test passed.")
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
