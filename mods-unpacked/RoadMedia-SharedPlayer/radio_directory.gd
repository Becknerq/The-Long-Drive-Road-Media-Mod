extends Node

signal search_finished(stations: Array, error: String)
signal lookup_finished(station: Dictionary, error: String)

const DISCOVERY_URL := "https://all.api.radio-browser.info/json/servers"
const USER_AGENT := "User-Agent: RoadMedia/0.3.0"
const MAX_RESULTS := 50
const MAX_MAP_RESULTS := 1000
const MAX_RESPONSE_BYTES := 2 * 1024 * 1024

var _request: HTTPRequest
var _servers: Array[String] = []
var _search_path := ""
var _server_index := 0
var _busy := false
var _lookup := false
var _map_search := false


func _ready() -> void:
	_request = HTTPRequest.new()
	_request.timeout = 12.0
	_request.body_size_limit = MAX_RESPONSE_BYTES
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)


func search(text: String) -> String:
	if _busy:
		return "A search is already in progress."
	var query := text.strip_edges()
	if query.length() > 100:
		return "Search text must be 100 characters or fewer."
	_search_path = "/json/stations/search?hidebroken=true&order=clickcount&reverse=true&limit=%d" % MAX_RESULTS
	if not query.is_empty():
		_search_path += "&name=" + query.uri_encode()
	_lookup = false
	_map_search = false
	return _begin()


func search_map(text: String, country: String) -> String:
	if _busy:
		return "A search is already in progress."
	var query := text.strip_edges()
	var code := country.strip_edges().to_upper()
	if query.length() > 100:
		return "Search text must be 100 characters or fewer."
	var pattern := RegEx.new()
	if pattern.compile("^[A-Z]{2}$") != OK:
		push_error("RoadMedia: failed to compile country code pattern.")
		return "Could not validate the country code."
	if not code.is_empty() and not pattern.search(code):
		return "Enter a two-letter country code, such as US or GB."
	_search_path = "/json/stations/search?hidebroken=true&has_geo_info=true&order=clickcount&reverse=true&limit=%d" % MAX_MAP_RESULTS
	if not query.is_empty():
		_search_path += "&name=" + query.uri_encode()
	if not code.is_empty():
		_search_path += "&countrycode=" + code
	_lookup = false
	_map_search = true
	return _begin()


func lookup(id: String) -> String:
	if _busy:
		return "A directory request is already in progress."
	if not is_station_id(id):
		return "Invalid station ID."
	_lookup = true
	_map_search = false
	_search_path = "/json/stations/byuuid/" + id.to_lower()
	return _begin()


func _begin() -> String:
	_busy = true
	_server_index = 0
	if _servers.is_empty():
		var error := _request.request(DISCOVERY_URL, [USER_AGENT])
		if error != OK:
			_busy = false
			return "Could not start directory discovery: " + error_string(error)
	else:
		_request_next_server.call_deferred()
	return ""


func _request_next_server() -> void:
	while _server_index < _servers.size():
		var url := "https://" + _servers[_server_index] + _search_path
		_server_index += 1
		var error := _request.request(url, [USER_AGENT])
		if error == OK:
			return
	_busy = false
	_servers.clear()
	_finish_error("Radio Browser servers are unavailable. Try again.")


func _finish_error(error: String) -> void:
	_busy = false
	if _lookup:
		lookup_finished.emit({}, error)
	else:
		search_finished.emit([], error)


func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var json := JSON.new()
	if _server_index == 0:
		if not ok or json.parse(body.get_string_from_utf8()) != OK:
			_finish_error("Could not discover Radio Browser servers. Check your connection.")
			return
		_servers = parse_servers(json.data)
		if _servers.is_empty():
			_finish_error("Radio Browser returned no valid servers.")
			return
		_servers.shuffle()
		_request_next_server.call_deferred()
		return
	if not ok or json.parse(body.get_string_from_utf8()) != OK or not json.data is Array:
		_request_next_server.call_deferred()
		return
	_busy = false
	var stations := parse_stations(json.data, MAX_MAP_RESULTS if _map_search else MAX_RESULTS, _map_search)
	if _lookup:
		if stations.is_empty() or stations[0]["url"].is_empty():
			lookup_finished.emit({}, "This station has no playable stream address.")
		else:
			lookup_finished.emit(stations[0], "")
	else:
		search_finished.emit(stations, "")


static func parse_servers(data: Variant) -> Array[String]:
	var result: Array[String] = []
	if not data is Array:
		return result
	var pattern := RegEx.new()
	if pattern.compile("^[a-z0-9][a-z0-9-]*\\.api\\.radio-browser\\.info$") != OK:
		push_error("RoadMedia: failed to compile directory server pattern.")
		return result
	for item: Variant in data:
		if not item is Dictionary or not item.get("name") is String:
			continue
		var name: String = item["name"].to_lower()
		if name.length() <= 100 and pattern.search(name) and not result.has(name):
			result.append(name)
	return result


static func parse_stations(data: Variant, limit := MAX_RESULTS, require_location := false) -> Array:
	var result: Array = []
	if not data is Array:
		return result
	for item: Variant in data:
		if not item is Dictionary or not item.get("name") is String or not item.get("stationuuid") is String:
			continue
		var name: String = item["name"].strip_edges()
		var id: String = item["stationuuid"].to_lower()
		if name.is_empty() or name.length() > 200 or not is_station_id(id):
			continue
		var country: Variant = item.get("countrycode", "")
		var url: Variant = item.get("url_resolved", "")
		if not url is String or not is_stream_url(url):
			url = ""
		var codec: Variant = item.get("codec", "")
		var station := {"name": name, "id": id, "country": country if country is String else "", "url": url,
			"codec": codec.to_upper() if codec is String else ""}
		if require_location:
			var lat: Variant = item.get("geo_lat")
			var lon: Variant = item.get("geo_long")
			if not (lat is int or lat is float) or not (lon is int or lon is float):
				continue
			if not is_finite(float(lat)) or not is_finite(float(lon)) \
					or absf(float(lat)) > 90.0 or absf(float(lon)) > 180.0:
				continue
			station["lat"] = float(lat)
			station["lon"] = float(lon)
		result.append(station)
		if result.size() >= limit:
			break
	return result


static func is_station_id(id: String) -> bool:
	var pattern := RegEx.new()
	if pattern.compile("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$") != OK:
		push_error("RoadMedia: failed to compile station ID pattern.")
		return false
	return pattern.search(id.to_lower()) != null


static func is_stream_url(url: String) -> bool:
	if url.length() > 2048 or (not url.begins_with("https://") and not url.begins_with("http://")):
		return false
	var pattern := RegEx.new()
	if pattern.compile("^https?://[^/@\\s:?#]+(?::[0-9]{1,5})?(?:[/?#][^\\s]*)?$") != OK:
		push_error("RoadMedia: failed to compile stream URL pattern.")
		return false
	return pattern.search(url) != null
