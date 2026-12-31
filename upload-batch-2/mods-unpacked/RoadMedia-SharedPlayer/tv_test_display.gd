extends Node

const TEST_VIDEO := "res://mods-unpacked/RoadMedia-SharedPlayer/tv-test.ogv"

var _viewport: SubViewport
var _material: StandardMaterial3D
var _screens: Array[Dictionary] = []


func is_active() -> bool:
	return _material != null


func start(screens: Array[MeshInstance3D]) -> String:
	if is_active():
		return "The TV test is already running."
	if screens.is_empty():
		return "No supported TVs found. Load a TV before starting the test."
	if not FileAccess.file_exists(TEST_VIDEO):
		return "The TV test clip is missing from the mod."

	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var player := VideoStreamPlayer.new()
	player.expand = true
	player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player.loop = true
	var stream := VideoStreamTheora.new()
	stream.file = TEST_VIDEO
	player.stream = stream
	viewport.add_child(player)
	add_child(viewport)
	player.play()
	if not player.is_playing():
		viewport.queue_free()
		return "Could not play the TV test clip. Check the game log."

	_viewport = viewport
	return show_texture(screens, viewport.get_texture())


func show_texture(screens: Array[MeshInstance3D], texture: Texture2D) -> String:
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_texture = texture
	for screen in screens:
		if not is_instance_valid(screen) or not screen.is_inside_tree():
			continue
		_screens.append({"screen": weakref(screen), "previous": screen.material_override})
		screen.material_override = _material
	if _screens.is_empty():
		stop()
		return "The TV screens are no longer available."
	return ""


func stop() -> void:
	for entry in _screens:
		var screen: MeshInstance3D = entry["screen"].get_ref()
		if is_instance_valid(screen) and screen.material_override == _material:
			screen.material_override = entry["previous"]
	_screens.clear()
	if is_instance_valid(_viewport):
		_viewport.queue_free()
	_viewport = null
	_material = null


func _exit_tree() -> void:
	stop()
