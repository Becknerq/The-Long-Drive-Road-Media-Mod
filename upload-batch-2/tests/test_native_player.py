import http.server
import os
import subprocess
import sys
import tempfile
import threading
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


class Handler(http.server.BaseHTTPRequestHandler):
    seen = []

    def do_GET(self):
        self.seen.append((self.path, self.headers.get("Referer")))
        if self.path == "/fixture.mp4":
            content = (Path(__file__).parent / "fixtures" / "black.mp4").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)
            return
        if self.path == "/playing":
            self.send_response(204)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        if self.path == "/video":
            self.wfile.write(
                b"<html><video id='v' muted autoplay src='/fixture.mp4'></video>"
                b"<script>window.ipc.postMessage("
                b"JSON.stringify({type:'_key_down',key:'a'}));"
                b"document.getElementById('v').onplaying=()=>"
                b"fetch('/playing').then(()=>location.href='/other');</script></html>"
            )


if len(sys.argv) not in (2, 3):
    raise SystemExit(
        "Usage: python tests/test_native_player.py <godot-console.exe> [standard-dll]"
    )

root = Path(__file__).resolve().parent.parent
archive = root / "RoadMedia-SharedPlayer.zip"
if not archive.is_file():
    raise SystemExit("Package the mod before running the native player test.")
binary = Path(sys.argv[2]) if len(sys.argv) == 3 else None
if binary is not None and not binary.is_file():
    raise SystemExit(f"Standard DLL not found: {binary}")

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
thread = threading.Thread(target=server.serve_forever)
thread.start()
try:
    with tempfile.TemporaryDirectory(prefix="roadmedia-test-") as appdata:
        candidate = archive
        if binary is not None:
            candidate = Path(appdata) / "standard.zip"
            binary_name = "mods-unpacked/RoadMedia-SharedPlayer/native/godot_wry.dll"
            with ZipFile(archive) as source, ZipFile(candidate, "w", ZIP_DEFLATED) as target:
                for entry in source.infolist():
                    if entry.filename != binary_name:
                        target.writestr(entry, source.read(entry))
                target.write(binary, binary_name)
        env = os.environ.copy()
        env["APPDATA"] = appdata
        url = f"http://127.0.0.1:{server.server_port}"
        subprocess.run(
            [sys.argv[1], "--path", str(root), "--script",
             "res://tests/test_native_player.gd", "--", str(candidate),
             url + "/video", url + "/other"],
            env=env,
            check=True,
            timeout=30,
        )
finally:
    server.shutdown()
    thread.join()
    server.server_close()

if ("/video", "http://roadmedia.test/") not in Handler.seen:
    raise SystemExit(f"Player identification header was not received: {Handler.seen}")
if not any(path == "/playing" for path, _ in Handler.seen):
    raise SystemExit(f"The local video did not start playing: {Handler.seen}")
if not any(path == "/other" and referer != "http://roadmedia.test/"
           for path, referer in Handler.seen):
    raise SystemExit(f"Identification header was sent to an unrelated page: {Handler.seen}")
print("Packaged WebView playback and request isolation passed")
