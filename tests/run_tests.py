import os
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Usage: python tests/run_tests.py <godot-console.exe>")

root = Path(__file__).resolve().parent.parent
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    sock.bind(("127.0.0.1", 0))
    port = str(sock.getsockname()[1])

command = [
    sys.argv[1], "--headless", "--path", str(root),
    "--script", "res://tests/test_media.gd", "--", port,
]
with tempfile.TemporaryDirectory(prefix="roadmedia-tests-") as appdata:
    env = os.environ.copy()
    env["APPDATA"] = appdata
    subprocess.run(command, check=True, timeout=30, env=env)
