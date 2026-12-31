extends SceneTree

var first_url := ""
var second_url := ""
var webview: Control
var watcher: InputWatcher


class InputWatcher extends Node:
	var injected_input := false

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.keycode == KEY_A:
			injected_input = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not ProjectSettings.load_resource_pack(args[0]):
		_fail("Could not mount the packaged mod.")
		return
	first_url = args[1]
	second_url = args[2]
	watcher = InputWatcher.new()
	root.add_child(watcher)
	var backend: Script = load("res://mods-unpacked/RoadMedia-SharedPlayer/youtube_player.gd")
	var error: String = backend._load_backend()
	if not error.is_empty():
		_fail(error)
		return
	webview = ClassDB.instantiate("RoadMediaWebView") as Control
	if webview.has_method("request_test_capture") or webview.has_method("test_capture_status") or webview.has_method("take_test_capture"):
		_fail("The standard build exposes experimental capture methods.")
		return
	webview.set("url", "about:blank")
	webview.set("devtools", false)
	webview.set("forward_input_events", false)
	webview.set("incognito", true)
	webview.set("data_directory", "user://roadmedia/test_webview")
	root.add_child(webview)
	if not webview.call("is_webview_ready"):
		_fail("WebView2 did not initialize.")
		return
	if not webview.has_method("is_game_foreground") or typeof(webview.call("is_game_foreground")) != TYPE_BOOL:
		_fail("WebView2 foreground detection is unavailable.")
		return
	if webview.call("was_referer_applied"):
		_fail("The request identity header was reported before navigation.")
		return
	webview.connect("page_load_finished", _on_page_loaded)
	if not webview.call("load_url_with_referer", first_url, "http://roadmedia.test"):
		_fail("WebView2 navigation failed.")
		return
	create_timer(15.0).timeout.connect(func() -> void: _fail("WebView test timed out."))


func _on_page_loaded(url: String) -> void:
	if url == second_url:
		await create_timer(0.5).timeout
		if watcher.injected_input:
			_fail("Web content injected input into the game.")
		elif not webview.call("was_referer_applied"):
			_fail("The initial request identity header was not observed.")
		else:
			quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
