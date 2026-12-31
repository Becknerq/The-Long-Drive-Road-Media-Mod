extends Node

signal selection_changed(video_id: String)

const YouTubeLink := preload("youtube_link.gd")

var video_id := ""


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.server_disconnected.connect(_on_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)


func can_change_selection() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func select_url(url: String) -> String:
	if not can_change_selection():
		return "Only the host can choose the shared video."
	var selected := YouTubeLink.video_id_from_url(url)
	if selected.is_empty():
		return "Enter a valid HTTPS YouTube video link."
	_set_selection(selected)
	if multiplayer.has_multiplayer_peer():
		_sync_selection.rpc(video_id)
	return ""


func _set_selection(selected: String) -> void:
	if video_id != selected:
		video_id = selected
		selection_changed.emit(video_id)


func _on_connected() -> void:
	_set_selection("")
	_request_selection.rpc_id(1)


func _on_disconnected() -> void:
	_set_selection("")


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_sync_selection.rpc_id(peer_id, video_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_selection() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1:
		_sync_selection.rpc_id(sender, video_id)


@rpc("authority", "call_remote", "reliable")
func _sync_selection(selected: String) -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1:
		return
	if not selected.is_empty() and not YouTubeLink.is_video_id(selected):
		push_warning("RoadMedia: rejected an invalid selection from the host.")
		return
	_set_selection(selected)
