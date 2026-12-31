extends RefCounted

const YouTubeLink := preload("youtube_link.gd")
const SOURCE_DIR := "res://mods-unpacked/RoadMedia-SharedPlayer/native/"
const NATIVE_DIR := "user://roadmedia/native/0.2.0/"
const PLAYER_SIZE := Vector2(480, 270)


static func is_valid_app_id(value: String) -> bool:
	if value.length() < 3 or value.length() > 253:
		return false
	var pattern := RegEx.new()
	if pattern.compile("^[A-Za-z0-9]+([.-][A-Za-z0-9]+)*$") != OK:
		push_error("RoadMedia: failed to compile app ID pattern.")
		return false
	return pattern.search(value) != null


static func surge_origin(value: String) -> String:
	var host := value.strip_edges().to_lower()
	if host.begins_with("https://"):
		host = host.trim_prefix("https://")
	if host.ends_with("/"):
		host = host.trim_suffix("/")
	var pattern := RegEx.new()
	if pattern.compile("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.surge\\.sh$") != OK:
		push_error("RoadMedia: failed to compile Surge hostname pattern.")
		return ""
	return "https://" + host if pattern.search(host) != null else ""


static func open_player(parent: Control, video_id: String, app_id: String, on_load := Callable(), hosted_url := "", options := {}) -> String:
	if not YouTubeLink.is_video_id(video_id):
		return "Choose a shared video first."
	var origin := surge_origin(hosted_url) if not hosted_url.is_empty() else ""
	if not hosted_url.is_empty() and origin.is_empty():
		return "Enter a valid HTTPS surge.sh address."
	if origin.is_empty() and not is_valid_app_id(app_id):
		return "Enter a valid YouTube client identifier before opening the player."
	if DisplayServer.get_name() == "headless":
		return "The player is unavailable in headless mode."
	var error := _load_backend()
	if not error.is_empty():
		return error
	var player := ClassDB.instantiate("RoadMediaWebView") as Control
	if not player:
		return "Could not create the WebView player."
	player.custom_minimum_size = PLAYER_SIZE
	player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player.size_flags_vertical = Control.SIZE_EXPAND_FILL
	player.set("full_window_size", false)
	player.set("url", origin + "/#v=" + video_id if not origin.is_empty() else "about:blank")
	player.set("html", "")
	player.set("devtools", false)
	player.set("forward_input_events", false)
	player.set("incognito", true)
	player.set("autoplay", false)
	player.set("data_directory", "user://roadmedia/webview")
	for property: String in options:
		player.set(property, options[property])
	parent.add_child(player)
	if not player.call("is_webview_ready"):
		player.queue_free()
		return "WebView2 could not start. Check the game log and WebView2 Runtime."
	if not origin.is_empty():
		return ""
	if on_load.is_valid():
		player.connect("page_load_finished", func(loaded_url: String) -> void:
			if loaded_url != "about:blank":
				on_load.call(player.call("was_referer_applied")))
	var url := "https://www.youtube.com/embed/" + video_id
	if not player.call("load_url_with_referer", url, "https://" + app_id):
		player.queue_free()
		return "Could not open the YouTube player. Check the game log."
	return ""


static func _load_backend() -> String:
	if ClassDB.class_exists("RoadMediaWebView"):
		return ""
	if OS.get_name() != "Windows":
		return "The WebView player currently supports Windows only."
	var directory := ProjectSettings.globalize_path(NATIVE_DIR)
	var err := DirAccess.make_dir_recursive_absolute(directory)
	if err != OK:
		return "Could not create the player directory: " + error_string(err)
	for filename: String in ["RoadMedia.gdextension", "godot_wry.dll"]:
		var source := SOURCE_DIR + filename
		var destination := NATIVE_DIR + filename
		var source_hash := FileAccess.get_sha256(source)
		if source_hash.is_empty():
			return "Player dependency missing from the mod: " + filename
		if FileAccess.file_exists(destination) and FileAccess.get_sha256(destination) == source_hash:
			continue
		var input := FileAccess.open(source, FileAccess.READ)
		if not input:
			return "Could not read the player dependency: " + filename
		var data := input.get_buffer(input.get_length())
		if data.size() != input.get_length():
			return "Could not read the complete player dependency: " + filename
		var output := FileAccess.open(destination, FileAccess.WRITE)
		if not output:
			return "Could not install the player dependency: " + filename
		output.store_buffer(data)
		output.flush()
		var write_error := output.get_error()
		output.close()
		if write_error != OK or FileAccess.get_sha256(destination) != source_hash:
			return "Could not verify the installed player dependency: " + filename
	var status := GDExtensionManager.load_extension(NATIVE_DIR + "RoadMedia.gdextension")
	if status != GDExtensionManager.LOAD_STATUS_OK and status != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
		return "Could not load the player extension (status %d). Check the game log." % status
	if not ClassDB.class_exists("RoadMediaWebView"):
		return "The player extension loaded without registering its WebView."
	return ""
