extends CanvasLayer

const Directory := preload("radio_directory.gd")
const YouTubePlayer := preload("youtube_player.gd")
const MapPage := preload("radio_map_page.gd")
const MAP_LINKS := [
	"https://www.openstreetmap.org/copyright",
	"https://openstreetmap.org/copyright",
	"https://www.openmaptiles.org/",
	"https://openmaptiles.org/",
	"https://openfreemap.org/",
	"https://maplibre.org/",
]

var controller: Node
var _directory: Node
var _webview: Control
var _slot: Control
var _query: LineEdit
var _country: LineEdit
var _search: Button
var _selected: Label
var _status: Label
var _map_status: Label
var _stations := {}
var _selected_id := ""
var _map_ready := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 114
	_directory = Directory.new()
	add_child(_directory)
	_directory.search_finished.connect(_on_search_finished)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.85)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(margin)
	var panel := PanelContainer.new()
	margin.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	var title := Label.new()
	title.text = "World radio map"
	title.add_theme_font_size_override("font_size", 22)
	column.add_child(title)
	var row := HBoxContainer.new()
	column.add_child(row)
	_query = LineEdit.new()
	_query.placeholder_text = "Station name (optional)"
	_query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_query)
	_country = LineEdit.new()
	_country.placeholder_text = "Country code (e.g. US)"
	_country.custom_minimum_size.x = 170
	_country.max_length = 2
	row.add_child(_country)
	_search = Button.new()
	_search.text = "Search map"
	_search.pressed.connect(_start_search)
	row.add_child(_search)
	_query.text_submitted.connect(func(_text: String) -> void: _start_search())
	_country.text_submitted.connect(func(_text: String) -> void: _start_search())
	_slot = Control.new()
	_slot.custom_minimum_size = Vector2(320, 220)
	_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slot.clip_contents = true
	column.add_child(_slot)
	_selected = Label.new()
	_selected.text = "Select a station pin. Click a numbered cluster to zoom in."
	column.add_child(_selected)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	if is_instance_valid(controller):
		controller.status_changed.connect(_on_player_status)
		tree_exiting.connect(func() -> void:
			if is_instance_valid(controller) and controller.status_changed.is_connected(_on_player_status):
				controller.status_changed.disconnect(_on_player_status))
	_map_status = Label.new()
	_map_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_map_status)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	var local := Button.new()
	local.text = "Play here"
	local.disabled = not is_instance_valid(controller)
	local.pressed.connect(func() -> void: _play(false))
	actions.add_child(local)
	var shared := Button.new()
	shared.text = "Play for everyone"
	shared.disabled = not is_instance_valid(controller) or not controller.can_share()
	shared.pressed.connect(func() -> void: _play(true))
	actions.add_child(shared)
	var close := Button.new()
	close.text = "Back to station list"
	close.pressed.connect(queue_free)
	actions.add_child(close)
	_start_map.call_deferred()
	_start_search()


func _start_map() -> void:
	if DisplayServer.get_name() == "headless":
		_map_status.text = "The map is unavailable in headless mode."
		return
	var error := YouTubePlayer._load_backend()
	if not error.is_empty():
		_map_status.text = error
		return
	_webview = ClassDB.instantiate("RoadMediaWebView") as Control
	if not _webview:
		_map_status.text = "Could not create the map browser."
		return
	_webview.set("url", "")
	_webview.set("html", MapPage.HTML)
	_webview.set("full_window_size", false)
	_webview.set("forward_input_events", true)
	_webview.set("focused_when_created", false)
	_webview.set("incognito", false)
	_webview.set("clipboard", false)
	_webview.set("devtools", false)
	_webview.set("data_directory", "user://roadmedia/map_webview")
	_webview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_webview.connect("ipc_message", _on_map_message)
	_slot.add_child(_webview)
	if not _webview.call("is_webview_ready"):
		_webview.queue_free()
		_webview = null
		_map_status.text = "WebView2 could not start the map."
		return
	_slot.item_rect_changed.connect(_resize_map)
	_resize_map.call_deferred()


func _resize_map() -> void:
	if is_instance_valid(_webview):
		_webview.call("resize")


func _start_search() -> void:
	var error: String = _directory.search_map(_query.text, _country.text)
	if not error.is_empty():
		_status.text = error
		return
	_search.disabled = true
	_selected_id = ""
	_stations.clear()
	_send_stations()
	_selected.text = "Select a station pin. Click a numbered cluster to zoom in."
	_status.text = "Searching Radio Browser..."


func _on_search_finished(stations: Array, error: String) -> void:
	_search.disabled = false
	if not error.is_empty():
		_status.text = error
		return
	_stations.clear()
	for station: Dictionary in stations:
		_stations[station["id"]] = station
	_send_stations()
	_status.text = "%d located stations. Showing up to %d popular results; search by name or country for more." % [
		stations.size(), Directory.MAX_MAP_RESULTS]


func _send_stations() -> void:
	if not _map_ready or not is_instance_valid(_webview):
		return
	var pins := []
	for station: Dictionary in _stations.values():
		pins.append({"id": station["id"], "lat": station["lat"], "lon": station["lon"]})
	_webview.call("eval", "window.roadMediaMap && window.roadMediaMap.setStations(%s)" % JSON.stringify(pins))


func _on_map_message(message: String) -> void:
	var data: Variant = JSON.parse_string(message)
	if not data is Dictionary or not data.get("roadmedia_map") is String:
		return
	match data["roadmedia_map"]:
		"ready":
			_map_ready = true
			_send_stations()
		"error":
			_map_status.text = str(data.get("message", "The map could not load."))
		"select":
			var id: Variant = data.get("id")
			if not id is String or not _stations.has(id):
				return
			_selected_id = id
			var station: Dictionary = _stations[id]
			_selected.text = station["name"] + (" (" + station["country"] + ")" if not station["country"].is_empty() else "")
		"link":
			var url: Variant = data.get("url")
			if url is String and url in MAP_LINKS:
				var error := OS.shell_open(url)
				if error != OK:
					_map_status.text = "Could not open map attribution: " + error_string(error)


func _play(shared: bool) -> void:
	if _selected_id.is_empty():
		_status.text = "Select a station pin first."
		return
	var error: String = controller.play_shared(_selected_id) if shared else controller.play_local(_selected_id)
	_status.text = error if not error.is_empty() else "Connecting. Turn on a nearby radio."


func _on_player_status(text: String) -> void:
	_status.text = text
