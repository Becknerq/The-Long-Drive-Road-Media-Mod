extends Node

const SharedSelection := preload("shared_selection.gd")
const YouTubePlayer := preload("youtube_player.gd")
const TVDiscovery := preload("tv_discovery.gd")
const TVTestDisplay := preload("tv_test_display.gd")
const TVYouTube := preload("tv_youtube.gd")
const RadioBrowser := preload("radio_browser.gd")
const RadioController := preload("radio_controller.gd")
const RadioInteraction := preload("radio_interaction.gd")
const VolumeSettings := preload("volume_settings.gd")
const CONFIG_PATH := "user://roadmedia_player.cfg"
const BROWSER_TV_TEST := "res://mods-unpacked/RoadMedia-SharedPlayer/browser_tv_test.gd"
const TV_MODEL_YOUTUBE := "res://mods-unpacked/RoadMedia-SharedPlayer/tv_model_youtube.gd"

var _selection: Node
var _window: CanvasLayer
var _tv_test: Node
var _browser_tv_test: Node
var _tv_youtube: Node
var _tv_model: Node
var _radio_browser: CanvasLayer
var _radio: Node
var _volumes := VolumeSettings.new()
var _volume_error := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_volume_error = _volumes.load_settings()
	if not _volume_error.is_empty():
		push_warning("RoadMedia: " + _volume_error)
	_selection = SharedSelection.new()
	_selection.name = "SharedSelection"
	add_child(_selection)
	_tv_test = TVTestDisplay.new()
	add_child(_tv_test)
	_tv_youtube = TVYouTube.new()
	add_child(_tv_youtube)
	_tv_youtube.set_user_volume(_volumes.video)
	_radio = RadioController.new()
	_radio.name = "RadioController"
	add_child(_radio)
	_radio.set_user_volume(_volumes.radio)
	var radio_interaction := RadioInteraction.new()
	radio_interaction.open_browser = _open_radio_browser
	radio_interaction.is_blocked = func() -> bool:
		return is_instance_valid(_window) or is_instance_valid(_radio_browser)
	add_child(radio_interaction)
	# Only present in development packages.
	if FileAccess.file_exists(BROWSER_TV_TEST):
		_browser_tv_test = load(BROWSER_TV_TEST).new()
		add_child(_browser_tv_test)
	if FileAccess.file_exists(TV_MODEL_YOUTUBE):
		_tv_model = load(TV_MODEL_YOUTUBE).new()
		# The same node name on every peer lets the host's start signal reach it.
		_tv_model.name = "TVModelYouTube"
		_tv_model.stop_others = func() -> void:
			_tv_test.stop()
			_tv_youtube.stop()
			if _browser_tv_test:
				_browser_tv_test.stop()
		add_child(_tv_model)
		_tv_model.set_user_volume(_volumes.video)


func _add_volume_slider(column: Control, label_text: String, initial: float, changed: Callable) -> void:
	var row := HBoxContainer.new()
	column.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 100
	row.add_child(label)
	var slider := HSlider.new()
	slider.name = label_text.replace(" ", "") + "Slider"
	slider.max_value = 100
	slider.step = 1
	slider.value = initial * 100.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var percent := Label.new()
	percent.custom_minimum_size.x = 44
	percent.text = "%d%%" % roundi(slider.value)
	row.add_child(percent)
	slider.value_changed.connect(func(value: float) -> void:
		percent.text = "%d%%" % roundi(value)
		changed.call(value / 100.0))


func _open_radio_browser() -> void:
	if is_instance_valid(_radio_browser):
		return
	_radio_browser = RadioBrowser.new()
	_radio_browser.controller = _radio
	get_tree().root.add_child(_radio_browser)


func _add_play_for_everyone_button(buttons: Control, link: LineEdit, hosted: LineEdit, status: Label, config: ConfigFile) -> void:
	var button := Button.new()
	button.text = "Play for everyone"
	button.disabled = not _selection.can_change_selection()
	button.pressed.connect(func() -> void:
		if not link.text.strip_edges().is_empty():
			var share_error: String = _selection.select_url(link.text)
			if not share_error.is_empty():
				status.text = share_error
				return
		_tv_model.stop_others.call()
		var host := hosted.text.strip_edges()
		var error: String = _tv_model.play_for_everyone(_selection, host)
		if not error.is_empty():
			status.text = error
			return
		status.text = "Loading the video for everyone..."
		config.set_value("youtube", "surge_origin", YouTubePlayer.surge_origin(host))
		var save_error := config.save(CONFIG_PATH)
		if save_error != OK:
			status.text += " Could not save player settings: " + error_string(save_error))
	buttons.add_child(button)


func _add_tv_model_button(window: Node, buttons: Control, hosted: LineEdit, status: Label, config: ConfigFile) -> void:
	var button := Button.new()
	button.text = "Stop TV model" if _tv_model.is_active() else "YouTube on model"
	button.pressed.connect(func() -> void:
		if _tv_model.is_active():
			_tv_model.stop()
			_tv_model.status = ""
			button.text = "YouTube on model"
			status.text = "YouTube on the TV model stopped."
			return
		if _tv_test.is_active() or _tv_youtube.is_active() or (_browser_tv_test and _browser_tv_test.is_active()):
			status.text = "Stop the other TV playback first."
			return
		var host := hosted.text.strip_edges()
		var error: String = _tv_model.start(_selection, host)
		if not error.is_empty():
			status.text = error
			return
		button.text = "Stop TV model"
		status.text = _tv_model.status
		config.set_value("youtube", "surge_origin", YouTubePlayer.surge_origin(host))
		var save_error := config.save(CONFIG_PATH)
		if save_error != OK:
			status.text += " Could not save player settings: " + error_string(save_error))
	buttons.add_child(button)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	window.add_child(timer)
	timer.timeout.connect(func() -> void:
		button.text = "Stop TV model" if _tv_model.is_active() else "YouTube on model"
		if not _tv_model.status.is_empty():
			status.text = _tv_model.status)


func _add_browser_tv_button(window: Node, buttons: Control, status: Label) -> void:
	var button := Button.new()
	button.text = "Stop browser TV" if _browser_tv_test.is_active() else "Test browser TV"
	button.pressed.connect(func() -> void:
		if _browser_tv_test.is_active():
			_browser_tv_test.stop()
			_browser_tv_test.status = ""
			status.text = "Browser TV test stopped."
			return
		if _tv_test.is_active() or (_tv_model and _tv_model.is_active()):
			status.text = "Stop the other TV playback first."
			return
		var error: String = _browser_tv_test.start(TVDiscovery.find_screens(get_tree().root))
		status.text = error if not error.is_empty() else _browser_tv_test.status)
	buttons.add_child(button)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	window.add_child(timer)
	timer.timeout.connect(func() -> void:
		button.text = "Stop browser TV" if _browser_tv_test.is_active() else "Test browser TV"
		if not _browser_tv_test.status.is_empty():
			status.text = _browser_tv_test.status)


func _exit_tree() -> void:
	if is_instance_valid(_window):
		_window.queue_free()
	if is_instance_valid(_radio_browser):
		_radio_browser.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or not key.ctrl_pressed or not key.shift_pressed:
		return
	if key.alt_pressed or key.meta_pressed or key.physical_keycode != KEY_Y:
		return
	var menu := get_node_or_null("/root/Menu")
	if menu and menu.get("capturing_input") == true:
		return
	get_viewport().set_input_as_handled()
	if is_instance_valid(_window):
		_window.queue_free()
	else:
		_open_window()


func _open_window() -> void:
	var window := CanvasLayer.new()
	window.layer = 112
	window.process_mode = Node.PROCESS_MODE_ALWAYS
	_window = window
	_tv_youtube.menu = window
	get_tree().root.add_child(window)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.7)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	window.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	window.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	var title := Label.new()
	title.text = "Road Media - development preview"
	title.add_theme_font_size_override("font_size", 22)
	column.add_child(title)
	var note := Label.new()
	note.text = "Playback is experimental. Hosted mode connects to Surge and YouTube; timing is not synchronized."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	var selected := Label.new()
	column.add_child(selected)
	var link := LineEdit.new()
	link.placeholder_text = "Paste a YouTube video link"
	column.add_child(link)
	var identity := LineEdit.new()
	identity.placeholder_text = "YouTube client identifier (if not using Surge)"
	column.add_child(identity)
	var hosted := LineEdit.new()
	hosted.placeholder_text = "Optional: your HTTPS surge.sh address"
	column.add_child(hosted)
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	var config := ConfigFile.new()
	var config_error := config.load(CONFIG_PATH)
	if config_error == OK:
		var saved_id: Variant = config.get_value("youtube", "app_id", "")
		if saved_id is String:
			identity.text = saved_id
		else:
			status.text = "The saved app ID is invalid; enter it again."
		var saved_host: Variant = config.get_value("youtube", "surge_origin", "")
		if saved_host is String:
			hosted.text = saved_host
		else:
			status.text = "The saved Surge address is invalid; enter it again."
	elif config_error != ERR_FILE_NOT_FOUND:
		status.text = "Could not read the player settings: " + error_string(config_error)
	var volume_status := Label.new()
	volume_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	volume_status.text = _volume_error
	column.add_child(volume_status)
	var save_volumes := func() -> void:
		_volume_error = _volumes.save_settings()
		volume_status.text = _volume_error
		if not _volume_error.is_empty():
			push_warning("RoadMedia: " + _volume_error)
	_add_volume_slider(column, "TV volume", _volumes.video, func(value: float) -> void:
		_volumes.video = value
		_tv_youtube.set_user_volume(value)
		if _tv_model:
			_tv_model.set_user_volume(value)
		save_volumes.call())
	_add_volume_slider(column, "Radio volume", _volumes.radio, func(value: float) -> void:
		_volumes.radio = value
		_radio.set_user_volume(value)
		save_volumes.call())
	var buttons := HBoxContainer.new()
	column.add_child(buttons)
	var share := Button.new()
	share.text = "Share selection"
	buttons.add_child(share)
	var find_tvs := Button.new()
	find_tvs.text = "Find TVs"
	find_tvs.pressed.connect(func() -> void:
		var count := TVDiscovery.find_screens(get_tree().root).size()
		status.text = "Found %d TV screen(s). In-world playback is not available yet." % count)
	buttons.add_child(find_tvs)
	var tv_test := Button.new()
	tv_test.text = "Stop TV test" if _tv_test.is_active() else "Test TV"
	tv_test.pressed.connect(func() -> void:
		if _browser_tv_test and _browser_tv_test.is_active():
			status.text = "Stop the browser TV test first."
			return
		if _tv_model and _tv_model.is_active():
			status.text = "Stop YouTube on the TV model first."
			return
		if _tv_test.is_active():
			_tv_test.stop()
			tv_test.text = "Test TV"
			status.text = "TV test stopped."
			return
		var error: String = _tv_test.start(TVDiscovery.find_screens(get_tree().root))
		if not error.is_empty():
			status.text = error
		else:
			tv_test.text = "Stop TV test"
			status.text = "Silent test video playing on loaded TVs. Close the preview to see them.")
	buttons.add_child(tv_test)
	if _browser_tv_test:
		_add_browser_tv_button(window, buttons, status)
	var submit := func() -> void:
		var error: String = _selection.select_url(link.text)
		status.text = error if not error.is_empty() else "Selection shared."
	share.pressed.connect(submit)
	link.text_submitted.connect(func(_text: String) -> void: submit.call())
	var play := Button.new()
	play.text = "Open player"
	buttons.add_child(play)
	var tv_youtube := Button.new()
	tv_youtube.text = "Stop TV YouTube" if _tv_youtube.is_active() else "YouTube on TV"
	buttons.add_child(tv_youtube)
	if _tv_model:
		_add_tv_model_button(window, buttons, hosted, status, config)
		var party := HBoxContainer.new()
		column.add_child(party)
		_add_play_for_everyone_button(party, link, hosted, status, config)
	var radio := Button.new()
	radio.name = "InternetRadioButton"
	radio.text = "Browse internet radio"
	radio.pressed.connect(func() -> void:
		_open_radio_browser()
		window.queue_free())
	column.add_child(radio)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(window.queue_free)
	buttons.add_child(close)

	var player_slot := PanelContainer.new()
	player_slot.name = "PlayerSlot"
	player_slot.custom_minimum_size = YouTubePlayer.PLAYER_SIZE
	player_slot.hide()
	column.add_child(player_slot)
	var stop_player := func() -> void:
		for child: Node in player_slot.get_children():
			player_slot.remove_child(child)
			child.queue_free()
		player_slot.hide()
		play.text = "Open player"
	var update_selection := func(id: String) -> void:
		if player_slot.visible:
			stop_player.call()
			status.text = "Selection changed. Open the player to watch the new video."
		selected.text = "Shared video: " + (id if not id.is_empty() else "none")
	update_selection.call(_selection.video_id)
	_selection.selection_changed.connect(update_selection)
	tv_youtube.pressed.connect(func() -> void:
		if _tv_youtube.is_active():
			_tv_youtube.stop()
			tv_youtube.text = "YouTube on TV"
			status.text = "TV YouTube stopped."
			return
		if _tv_model and _tv_model.is_active():
			status.text = "Stop YouTube on the TV model first."
			return
		stop_player.call()
		var error: String = _tv_youtube.start(_selection, hosted.text.strip_edges())
		if not error.is_empty():
			status.text = error
			return
		tv_youtube.text = "Stop TV YouTube"
		config.set_value("youtube", "surge_origin", YouTubePlayer.surge_origin(hosted.text))
		var save_error := config.save(CONFIG_PATH)
		status.text = "Close this window and face a TV up close. Press Ctrl+Shift+U to use the player's controls."
		if save_error != OK:
			status.text += " Could not save player settings: " + error_string(save_error))
	window.tree_exiting.connect(func() -> void:
		if _selection.selection_changed.is_connected(update_selection):
			_selection.selection_changed.disconnect(update_selection))
	play.pressed.connect(func() -> void:
		if player_slot.visible:
			stop_player.call()
			status.text = "Player closed."
			return
		var app_id := identity.text.strip_edges()
		var host := hosted.text.strip_edges()
		if not host.is_empty() and YouTubePlayer.surge_origin(host).is_empty():
			status.text = "Enter a valid HTTPS surge.sh address."
			return
		if host.is_empty() and not YouTubePlayer.is_valid_app_id(app_id):
			status.text = "Enter a valid YouTube client identifier before opening the player."
			return
		if _selection.video_id.is_empty():
			status.text = "Choose a shared video first."
			return
		play.disabled = true
		player_slot.show()
		await get_tree().process_frame
		await get_tree().process_frame
		if not is_instance_valid(window) or not window.is_inside_tree() or window.is_queued_for_deletion():
			return
		if not player_slot.visible:
			play.disabled = false
			return
		var player_rect := player_slot.get_global_rect()
		var screen_rect := get_viewport().get_visible_rect()
		if not screen_rect.encloses(player_rect) or player_rect.size.x < 480 or player_rect.size.y < 270:
			stop_player.call()
			status.text = "Increase the game window size to show the entire player."
		else:
			var report_header := func(applied: bool) -> void:
				if not is_instance_valid(window) or not player_slot.visible:
					return
				var diagnostic := "applied" if applied else "not observed"
				status.text = "Player request identity header: " + diagnostic + ". This does not confirm YouTube received it."
			var error := YouTubePlayer.open_player(player_slot, _selection.video_id, app_id, report_header, host)
			if not error.is_empty():
				stop_player.call()
				status.text = error
			else:
				config.set_value("youtube", "app_id", app_id)
				config.set_value("youtube", "surge_origin", YouTubePlayer.surge_origin(host) if not host.is_empty() else "")
				var save_error := config.save(CONFIG_PATH)
				play.text = "Close player"
				status.text = "Player opened. Use YouTube's controls to start playback."
				if save_error != OK:
					status.text += " Could not save player settings: " + error_string(save_error)
		play.disabled = false)
	var stop_on_resize := func() -> void:
		if player_slot.visible:
			stop_player.call()
			status.text = "Player closed because the game window changed size."
	var viewport := get_viewport()
	viewport.size_changed.connect(stop_on_resize)
	window.tree_exiting.connect(func() -> void:
		if is_instance_valid(viewport) and viewport.size_changed.is_connected(stop_on_resize):
			viewport.size_changed.disconnect(stop_on_resize))
	var visibility_timer := Timer.new()
	visibility_timer.wait_time = 0.25
	visibility_timer.autostart = true
	window.add_child(visibility_timer)
	visibility_timer.timeout.connect(func() -> void:
		if player_slot.get_child_count() == 0:
			return
		var player := player_slot.get_child(0)
		if not player.call("is_game_foreground"):
			stop_player.call()
			status.text = "Player closed because the game is no longer in the foreground.")
	link.grab_focus()

	var core := get_node_or_null("/root/Core")
	if core and core.has_method("request_free_mouse"):
		core.call("request_free_mouse", window)
		window.tree_exiting.connect(func() -> void:
			if is_instance_valid(core) and core.has_method("release_free_mouse"):
				core.call("release_free_mouse", window))
