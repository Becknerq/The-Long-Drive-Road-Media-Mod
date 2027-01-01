extends SceneTree

const RadioBrowser := preload("res://mods-unpacked/RoadMedia-SharedPlayer/radio_browser.gd")

var _searches := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var browser := RadioBrowser.new()
	root.add_child(browser)
	browser._directory.search_finished.connect(func(stations: Array, error: String) -> void:
		if not error.is_empty() or stations.is_empty() or browser._results.item_count != stations.size():
			printerr("Live station search failed: ", error)
			quit(1)
			return
		_searches += 1
		print("Live station search ", _searches, " returned ", stations.size(), " stations.")
		if _searches == 1:
			browser._query.text = "rock"
			browser._start_search.call_deferred()
		else:
			quit())
	browser._query.text = "jazz"
	browser._start_search()
	create_timer(45.0).timeout.connect(func() -> void:
		printerr("Live station search timed out.")
		quit(1))
