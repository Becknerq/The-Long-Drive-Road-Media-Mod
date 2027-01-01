extends RefCounted

const TV_SCENE := "res://assets/items/pickupable/lights/ujtv/ujtv.tscn"
const SCREEN_PATH := NodePath("ujtv/Kepernyo")
const MAX_AUDIO_DISTANCE := 15.0
const FULL_VOLUME_DISTANCE := 2.0


static func find_screens(root: Node) -> Array[MeshInstance3D]:
	var screens: Array[MeshInstance3D] = []
	var pending: Array[Node] = [root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node.scene_file_path == TV_SCENE:
			var screen := node.get_node_or_null(SCREEN_PATH) as MeshInstance3D
			if screen:
				screens.append(screen)
		pending.append_array(node.get_children())
	return screens


static func volume_percent(screens: Array[MeshInstance3D], user_volume: float) -> int:
	var nearest := INF
	for screen in screens:
		if not is_instance_valid(screen) or not screen.is_inside_tree() or not screen.is_visible_in_tree():
			continue
		var camera := screen.get_viewport().get_camera_3d()
		if camera:
			var center := screen.global_transform * screen.get_aabb().get_center()
			nearest = minf(nearest, camera.global_position.distance_to(center))
	if nearest >= MAX_AUDIO_DISTANCE:
		return 0
	return roundi(100.0 * clampf(user_volume, 0.0, 1.0) * minf(1.0, FULL_VOLUME_DISTANCE / maxf(nearest, 0.01)))
