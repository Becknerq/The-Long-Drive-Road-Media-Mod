extends SceneTree


class FakeController extends Node:
	signal status_changed(text: String)
	var local_id := ""
	var shared_id := ""

	func can_share() -> bool:
		return true

	func play_local(id: String) -> String:
		local_id = id
		return ""

	func play_shared(id: String) -> String:
		shared_id = id
		return ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Expected the development package.")
		return
	var controller := FakeController.new()
	root.add_child(controller)
	var map: CanvasLayer = load("res://mods-unpacked/RoadMedia-SharedPlayer/radio_map.gd").new()
	map.controller = controller
	root.add_child(map)
	root.grab_focus()
	var deadline := Time.get_ticks_msec() + 45000
	while (not map._map_ready or map._search.disabled) and Time.get_ticks_msec() < deadline:
		await process_frame
	if not map._map_ready or map._stations.is_empty():
		_fail("Map or station search did not load: %s / %s" % [map._map_status.text, map._status.text])
		return
	var station: Dictionary = map._stations.values()[0]
	var id: String = station["id"]
	var native: Control = map._webview
	var attribution := {"links": []}
	native.connect("ipc_message", func(message: String) -> void:
		var data: Variant = JSON.parse_string(message)
		if data is Dictionary and data.get("roadmedia_map_test") == "attribution":
			attribution.links = data.get("links", []))
	native.call("eval", """window.ipc.postMessage(JSON.stringify({
		roadmedia_map_test:'attribution',
		links:Array.from(document.querySelectorAll('.maplibregl-ctrl-attrib a')).map(link => link.href)
	}))""")
	await create_timer(0.5).timeout
	if attribution.links.is_empty():
		_fail("The map did not display attribution links.")
		return
	for link: String in attribution.links:
		if link not in map.MAP_LINKS:
			_fail("Map attribution link is not available: " + link)
			return
	var script := """(() => {
		const map = window.roadMediaMap.map;
		const point = [%s, %s];
		map.jumpTo({center:point, zoom:15.5});
		const click = () => {
			const pixel = map.project(point);
			const features = map.queryRenderedFeatures(pixel, {layers:['station']});
			if (features.some(f => f.properties.id === %s)) {
				map.fire('click', {point:pixel, lngLat:map.unproject(pixel)});
			} else setTimeout(click, 500);
		};
		setTimeout(click, 1000);
	})()""" % [station["lon"], station["lat"], JSON.stringify(id)]
	native.call("eval", script)
	deadline = Time.get_ticks_msec() + 20000
	while map._selected_id.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	if map._selected_id.is_empty():
		_fail("The map did not render or select a station pin: " + map._map_status.text)
		return
	if not map._map_status.text.is_empty():
		_fail("The map reported a data-loading error: " + map._map_status.text)
		return
	map._play(false)
	map._play(true)
	if controller.local_id != map._selected_id or controller.shared_id != map._selected_id:
		_fail("The selected map station did not reach both radio actions.")
		return
	print("Map tiles, station pin selection, and local/shared actions passed.")
	map.queue_free()
	controller.queue_free()
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
