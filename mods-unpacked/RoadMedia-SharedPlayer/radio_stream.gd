extends Node

signal state_changed(state: String)
signal failed(error: String)

const YouTubePlayer := preload("youtube_player.gd")
const Directory := preload("radio_directory.gd")
const PLAYER_SIZE := Vector2(320, 180)

var status := ""
var _webview: Control
var _holder: Control
var _volume := 0.0
var _page_loaded := false
var _generation := 0
var _playing := false


func start(url: String, codec := "") -> String:
	if not Directory.is_stream_url(url):
		return "The station has an invalid stream address."
	if DisplayServer.get_name() == "headless":
		return "Radio playback is unavailable in headless mode."
	var error := YouTubePlayer._load_backend()
	if not error.is_empty():
		return error
	stop()
	_holder = Control.new()
	add_child(_holder)
	_webview = ClassDB.instantiate("RoadMediaWebView") as Control
	if not _webview:
		stop()
		return "Could not create the radio player."
	_webview.set("url", "")
	_webview.set("html", _player_html(url, codec))
	_webview.set("devtools", false)
	_webview.set("clipboard", false)
	_webview.set("forward_input_events", true)
	_webview.set("incognito", true)
	_webview.set("autoplay", true)
	_webview.set("focused_when_created", false)
	_webview.set("full_window_size", false)
	_webview.set("data_directory", "user://roadmedia/radio_webview")
	_webview.position = -PLAYER_SIZE * 2
	_webview.size = PLAYER_SIZE
	_webview.connect("ipc_message", _on_message)
	_webview.connect("page_load_finished", _on_page_loaded)
	_holder.add_child(_webview)
	if not _webview.call("is_webview_ready"):
		stop()
		return "WebView2 could not start the radio player."
	_webview.call("resize")
	_webview.call("set_input_enabled", false)
	_set_status("Connecting to station...")
	var generation := _generation
	get_tree().create_timer(20.0).timeout.connect(func() -> void:
		if generation == _generation and is_active() and not _playing:
			_fail("The station did not start. It may be offline or unavailable."))
	return ""


func stop() -> void:
	_generation += 1
	if is_instance_valid(_webview):
		if _webview.is_connected("ipc_message", _on_message):
			_webview.disconnect("ipc_message", _on_message)
		if _webview.is_connected("page_load_finished", _on_page_loaded):
			_webview.disconnect("page_load_finished", _on_page_loaded)
	if is_instance_valid(_holder):
		_holder.queue_free()
	_holder = null
	_webview = null
	_page_loaded = false
	_playing = false


func is_active() -> bool:
	return is_instance_valid(_webview)


func is_playing() -> bool:
	return _playing


func set_volume(value: float) -> void:
	_volume = clampf(value, 0.0, 1.0)
	if _page_loaded and is_instance_valid(_webview):
		_webview.call("eval", "if (window.radioAudio) window.radioAudio.volume = %s;" % str(_volume))


func _on_page_loaded(_url: String) -> void:
	_page_loaded = true
	set_volume(_volume)


func _on_message(message: String) -> void:
	var data: Variant = JSON.parse_string(message)
	if not data is Dictionary or not data.get("roadmedia_radio") is String:
		return
	match data["roadmedia_radio"]:
		"ready":
			_page_loaded = true
			set_volume(_volume)
		"playing":
			_page_loaded = true
			_playing = true
			set_volume(_volume)
			_set_status("Station is playing.")
		"error":
			_fail("The station could not play. It may be offline or use an unsupported format.")


func _set_status(text: String) -> void:
	status = text
	state_changed.emit(text)


func _fail(text: String) -> void:
	_set_status(text)
	failed.emit(text)


static func _player_html(url: String, codec: String) -> String:
	var safe_url := JSON.stringify(url).replace("<", "\\u003c")
	var use_mp3 := "true" if codec.to_upper() == "MP3" else "false"
	return """<!doctype html><meta charset="utf-8"><script>
	const audio = new Audio();
	const streamUrl = %s;
	const useMp3 = %s;
	window.radioAudio = audio;
	audio.volume = 0;
	audio.addEventListener("playing", () => window.ipc.postMessage(JSON.stringify({roadmedia_radio:"playing"})));
	audio.addEventListener("error", () => window.ipc.postMessage(JSON.stringify({roadmedia_radio:"error"})));
	window.ipc.postMessage(JSON.stringify({roadmedia_radio:"ready"}));
	const reportError = () => window.ipc.postMessage(JSON.stringify({roadmedia_radio:"error"}));
	const direct = () => {
		audio.src = streamUrl;
		audio.play().catch(reportError);
	};
	const update = (buffer, operation) => new Promise((resolve, reject) => {
		const cleanup = () => {
			buffer.removeEventListener("updateend", done);
			buffer.removeEventListener("error", failed);
		};
		const done = () => { cleanup(); resolve(); };
		const failed = () => { cleanup(); reject(new Error("Audio buffering failed")); };
		buffer.addEventListener("updateend", done);
		buffer.addEventListener("error", failed);
		try { operation(); } catch (error) { cleanup(); reject(error); }
	});
	const playMp3 = async () => {
		const response = await fetch(streamUrl);
		if (!response.ok || !response.body) throw new Error("Stream request failed");
		const media = new MediaSource();
		const opened = new Promise((resolve, reject) => {
			media.addEventListener("sourceopen", resolve, {once:true});
			media.addEventListener("sourceclose", () => reject(new Error("Audio source closed")), {once:true});
		});
		audio.src = URL.createObjectURL(media);
		await opened;
		const buffer = media.addSourceBuffer("audio/mpeg");
		buffer.mode = "sequence";
		const reader = response.body.getReader();
		let started = false;
		while (true) {
			if (started && buffer.buffered.length) {
				while (buffer.buffered.end(buffer.buffered.length - 1) - audio.currentTime > 12) {
					await new Promise(resolve => setTimeout(resolve, 500));
				}
				if (audio.currentTime > 20 && buffer.buffered.start(0) < audio.currentTime - 15) {
					await update(buffer, () => buffer.remove(0, audio.currentTime - 15));
				}
			}
			const part = await reader.read();
			if (part.done) throw new Error("Station stream ended");
			await update(buffer, () => buffer.appendBuffer(part.value));
			if (!started && buffer.buffered.length) {
				started = true;
				await audio.play();
			}
		}
	};
	if (useMp3 && window.MediaSource && MediaSource.isTypeSupported("audio/mpeg")) {
		playMp3().catch(() => {
			if (audio.currentTime > 0) reportError();
			else direct();
		});
	} else {
		direct();
	}
	</script>""" % [safe_url, use_mp3]
