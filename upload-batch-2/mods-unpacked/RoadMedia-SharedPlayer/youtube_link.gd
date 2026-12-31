extends RefCounted

const ID_PATTERN := "^[A-Za-z0-9_-]{11}$"
const HOSTS := ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]


static func is_video_id(value: String) -> bool:
	var pattern := RegEx.new()
	if pattern.compile(ID_PATTERN) != OK:
		push_error("RoadMedia: failed to compile YouTube video ID pattern.")
		return false
	return pattern.search(value) != null


static func video_id_from_url(value: String) -> String:
	var url := value.strip_edges()
	if not url.begins_with("https://"):
		return ""
	var address := url.trim_prefix("https://")
	var slash := address.find("/")
	if slash < 0:
		return ""
	var host := address.substr(0, slash).to_lower()
	var path_and_query := address.substr(slash + 1).split("#", true, 1)[0]
	var parts := path_and_query.split("?", true, 1)
	var path: String = parts[0]
	var candidate := ""
	if host == "youtu.be":
		candidate = path
	elif host in HOSTS:
		if path == "watch" and parts.size() == 2:
			var found_video_parameter := false
			for parameter: String in parts[1].split("&"):
				var pair := parameter.split("=", true, 1)
				if pair[0] == "v":
					if pair.size() != 2 or found_video_parameter:
						return ""
					found_video_parameter = true
					candidate = pair[1]
		elif path.begins_with("live/"):
			candidate = path.trim_prefix("live/")
		elif path.begins_with("shorts/"):
			candidate = path.trim_prefix("shorts/")
		elif path.begins_with("embed/"):
			candidate = path.trim_prefix("embed/")
	return candidate if is_video_id(candidate) else ""
