extends CanvasLayer

const Directory := preload("radio_directory.gd")
const RadioMap := preload("radio_map.gd")

var _directory: Node
var _query: LineEdit
var _results: ItemList
var _status: Label
var _search: Button
var controller: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 113
	_directory = Directory.new()
	add_child(_directory)
	_directory.search_finished.connect(_on_search_finished)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.7)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	var title := Label.new()
	title.text = "Internet radio - station browser"
	title.add_theme_font_size_override("font_size", 22)
	column.add_child(title)
	var note := Label.new()
	note.text = "Select a station, then turn on a nearby in-game radio."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	var row := HBoxContainer.new()
	column.add_child(row)
	_query = LineEdit.new()
	_query.placeholder_text = "Station name (leave blank for popular stations)"
	_query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_query)
	_search = Button.new()
	_search.text = "Search"
	_search.pressed.connect(_start_search)
	row.add_child(_search)
	_query.text_submitted.connect(func(_text: String) -> void: _start_search())
	_results = ItemList.new()
	_results.custom_minimum_size = Vector2(0, 260)
	column.add_child(_results)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	var map_button := Button.new()
	map_button.name = "WorldMapButton"
	map_button.text = "World map"
	map_button.pressed.connect(func() -> void:
		var map := RadioMap.new()
		map.controller = controller
		add_child(map))
	actions.add_child(map_button)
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
	var stop := Button.new()
	stop.text = "Stop here"
	stop.disabled = not is_instance_valid(controller)
	stop.pressed.connect(func() -> void: controller.stop_here())
	actions.add_child(stop)
	var stop_shared := Button.new()
	stop_shared.text = "Stop shared"
	stop_shared.disabled = not is_instance_valid(controller) or not controller.can_share()
	stop_shared.pressed.connect(func() -> void:
		var error: String = controller.stop_shared()
		if not error.is_empty():
			_status.text = error)
	actions.add_child(stop_shared)
	_status = Label.new()
	_status.text = "Searches connect to Radio Browser."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	if is_instance_valid(controller):
		if not controller.status.is_empty():
			_status.text = controller.status
		controller.status_changed.connect(_on_player_status)
		tree_exiting.connect(func() -> void:
			if is_instance_valid(controller) and controller.status_changed.is_connected(_on_player_status):
				controller.status_changed.disconnect(_on_player_status))
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(queue_free)
	column.add_child(close)
	var core := get_node_or_null("/root/Core")
	if core and core.has_method("request_free_mouse"):
		core.call("request_free_mouse", self)
		tree_exiting.connect(func() -> void:
			if is_instance_valid(core) and core.has_method("release_free_mouse"):
				core.call("release_free_mouse", self))
	_query.grab_focus()


func _start_search() -> void:
	var error: String = _directory.search(_query.text)
	if not error.is_empty():
		_status.text = error
		return
	_search.disabled = true
	_results.clear()
	_status.text = "Searching..."


func _on_search_finished(stations: Array, error: String) -> void:
	_search.disabled = false
	if not error.is_empty():
		_status.text = error
		return
	for station: Dictionary in stations:
		var country: String = station["country"]
		_results.add_item(station["name"] + (" (" + country + ")" if not country.is_empty() else ""))
		_results.set_item_metadata(_results.item_count - 1, station["id"])
	_status.text = "%d stations found. Select one to play." % stations.size()


func _play(shared: bool) -> void:
	var selection := _results.get_selected_items()
	if selection.is_empty():
		_status.text = "Select a station first."
		return
	var id: String = _results.get_item_metadata(selection[0])
	var error: String = controller.play_shared(id) if shared else controller.play_local(id)
	if not error.is_empty():
		_status.text = error


func _on_player_status(text: String) -> void:
	_status.text = text
