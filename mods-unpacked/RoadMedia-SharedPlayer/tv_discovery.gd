extends RefCounted

const TV_SCENE := "res://assets/items/pickupable/lights/ujtv/ujtv.tscn"
const SCREEN_PATH := NodePath("ujtv/Kepernyo")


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
