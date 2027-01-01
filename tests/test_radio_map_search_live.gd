extends SceneTree

const Directory := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_directory.gd")

var _directory: Node
var _stage := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_directory = Directory.new()
	root.add_child(_directory)
	_directory.search_finished.connect(_finished)
	var error: String = _directory.search_map("101 smooth jazz", "US")
	if not error.is_empty():
		_fail(error)
		return
	create_timer(60).timeout.connect(func() -> void: _fail("Map search timed out."))


func _finished(stations: Array, error: String) -> void:
	if not error.is_empty() or stations.is_empty():
		_fail("Map search failed: " + error)
		return
	for station: Dictionary in stations:
		if station["country"] != ("US" if _stage == 0 else "JP") \
				or not station.has("lat") or not station.has("lon"):
			_fail("Map search returned an invalid station: " + str(station))
			return
	print("Map search returned %d located stations." % stations.size())
	if _stage == 0:
		_stage = 1
		var next_error: String = _directory.search_map("", "JP")
		if not next_error.is_empty():
			_fail(next_error)
	else:
		quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
