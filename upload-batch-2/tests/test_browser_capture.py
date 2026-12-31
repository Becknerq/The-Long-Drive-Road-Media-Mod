import http.server
import os
import subprocess
import sys
import tempfile
import threading
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


class Handler(http.server.BaseHTTPRequestHandler):
    playing = threading.Event()

    def log_message(self, format, *args):
        pass

    def do_GET(self):
        if self.path == "/capture-test":
            content = (
                b"<!doctype html><style>html,body{margin:0;width:100%;height:100%;"
                b"background:black}video{width:100%;height:100%;object-fit:fill}</style>"
                b"<video id='v' muted autoplay loop playsinline src='/fixture.mp4'></video>"
                b"<script>document.getElementById('v').onplaying=()=>fetch('/playing');</script>"
            )
            content_type = "text/html"
        elif self.path == "/fixture.mp4":
            content = (Path(__file__).parent / "fixtures" / "browser-test.mp4").read_bytes()
            content_type = "video/mp4"
        elif self.path == "/playing":
            self.playing.set()
            self.send_response(204)
            self.end_headers()
            return
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)


if len(sys.argv) != 3:
    raise SystemExit(
        "Usage: python tests/test_browser_capture.py <godot-console.exe> <prototype-dll>"
    )

root = Path(__file__).resolve().parent.parent
archive = root / "RoadMedia-SharedPlayer.zip"
binary = Path(sys.argv[2])
binary_name = "mods-unpacked/RoadMedia-SharedPlayer/native/godot_wry.dll"
if not archive.is_file() or not binary.is_file():
    raise SystemExit("Package the mod and build the capture-prototype feature first.")

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
thread = threading.Thread(target=server.serve_forever)
thread.start()
try:
    with tempfile.TemporaryDirectory(prefix="roadmedia-capture-") as temp:
        candidate = Path(temp) / "prototype.zip"
        with ZipFile(archive) as source, ZipFile(candidate, "w", ZIP_DEFLATED) as target:
            for entry in source.infolist():
                if entry.filename != binary_name:
                    target.writestr(entry, source.read(entry))
            target.write(binary, binary_name)
        env = os.environ.copy()
        env["APPDATA"] = temp
        url = f"http://127.0.0.1:{server.server_port}/capture-test"
        subprocess.run(
            [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
             "--script", "res://tests/test_browser_capture.gd", "--", str(candidate), url],
            env=env,
            check=True,
            timeout=45,
        )
        if not Handler.playing.is_set():
            raise SystemExit("The local browser video never reported playback.")
finally:
    server.shutdown()
    thread.join()
    server.server_close()
