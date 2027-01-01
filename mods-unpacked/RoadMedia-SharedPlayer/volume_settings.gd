extends RefCounted

const CONFIG_PATH := "user://roadmedia_volume.cfg"

var video := 1.0
var radio := 1.0
var _load_error := ""


func load_settings(path := CONFIG_PATH) -> String:
	var config := ConfigFile.new()
	var error := config.load(path)
	if error == ERR_FILE_NOT_FOUND:
		return ""
	if error != OK:
		_load_error = "Could not read volume settings: " + error_string(error)
		return _load_error
	var saved_video: Variant = config.get_value("volume", "video", 1.0)
	var saved_radio: Variant = config.get_value("volume", "radio", 1.0)
	if not _valid_volume(saved_video) or not _valid_volume(saved_radio):
		_load_error = "The saved volume settings are invalid."
		return _load_error
	video = float(saved_video)
	radio = float(saved_radio)
	return ""


func save_settings(path := CONFIG_PATH) -> String:
	if not _load_error.is_empty():
		return _load_error + " Changes are not being saved."
	var config := ConfigFile.new()
	config.set_value("volume", "video", video)
	config.set_value("volume", "radio", radio)
	var error := config.save(path)
	return "" if error == OK else "Could not save volume settings: " + error_string(error)


static func _valid_volume(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number >= 0.0 and number <= 1.0
