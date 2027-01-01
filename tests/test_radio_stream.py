import http.server
import io
import math
import os
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave
from pathlib import Path

if len(sys.argv) not in (2, 3):
    raise SystemExit("Usage: python tests/test_radio_stream.py <godot-console.exe> [package.zip]")

root = Path(__file__).resolve().parent.parent
archive = Path(sys.argv[2]) if len(sys.argv) == 3 else root / "radio-test-build" / "RoadMedia-SharedPlayer.zip"
if not archive.is_file():
    raise SystemExit("The development package is needed for its native WebView DLL.")

buffer = io.BytesIO()
with wave.open(buffer, "wb") as audio:
    audio.setparams((1, 2, 22050, 0, "NONE", "not compressed"))
    audio.writeframes(b"".join(
        struct.pack("<h", round(2000 * math.sin(2 * math.pi * 440 * i / 22050)))
        for i in range(22050 * 5)
    ))
payload = buffer.getvalue()
mp3_payload = (root / "tests" / "fixtures" / "radio-tone.mp3").read_bytes()


class Handler(http.server.BaseHTTPRequestHandler):
    seen = False
    live_requests = []
    fallback_requests = []

    def do_GET(self):
        if self.path == "/no-cors.mp3":
            type(self).fallback_requests.append(self.headers.get("Range"))
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Content-Length", str(len(mp3_payload)))
            self.end_headers()
            try:
                self.wfile.write(mp3_payload)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if self.path == "/live.mp3":
            type(self).live_requests.append(self.headers.get("Range"))
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            try:
                while True:
                    self.wfile.write(mp3_payload)
                    self.wfile.flush()
                    time.sleep(0.25)
            except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
                pass
            return
        if self.path == "/bad":
            self.send_error(404)
            return
        type(self).seen = True
        self.send_response(200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        try:
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError):
            pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
server.daemon_threads = True
thread = threading.Thread(target=server.serve_forever)
thread.start()
try:
    with tempfile.TemporaryDirectory(prefix="roadmedia-radio-") as appdata:
        env = os.environ.copy()
        env["APPDATA"] = appdata
        subprocess.run(
            [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
             "--script", "res://tests/test_radio_stream.gd", "--", str(archive),
             f"http://127.0.0.1:{server.server_port}/audio.wav"],
            env=env, check=True, timeout=40,
        )
        subprocess.run(
            [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
             "--script", "res://tests/test_radio_stream.gd", "--", str(archive),
             f"http://127.0.0.1:{server.server_port}/no-cors.mp3", "MP3"],
            env=env, check=True, timeout=40,
        )
        subprocess.run(
            [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
             "--script", "res://tests/test_radio_stream.gd", "--", str(archive),
             f"http://127.0.0.1:{server.server_port}/live.mp3", "MP3"],
            env=env, check=True, timeout=40,
        )
finally:
    server.shutdown()
    thread.join()
    server.server_close()

if not Handler.seen:
    raise SystemExit("The player never requested the audio stream.")
if not Handler.live_requests or Handler.live_requests[0] is not None:
    raise SystemExit(f"The non-seekable MP3 was not fetched as a stream: {Handler.live_requests}")
if (len(Handler.fallback_requests) < 2 or Handler.fallback_requests[0] is not None
        or Handler.fallback_requests[1] is None):
    raise SystemExit(f"MP3 without CORS did not fall back to direct audio: {Handler.fallback_requests}")
print("WebView audio fixture test passed")
