import os
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Usage: python tests/test_browser_tv.py <godot-console.exe>")

root = Path(__file__).resolve().parent.parent
archive = root / "dev-build" / "RoadMedia-SharedPlayer.zip"
if not archive.is_file():
    raise SystemExit("Run python package.py --browser-tv first.")

with tempfile.TemporaryDirectory(prefix="roadmedia-tv-") as appdata:
    env = os.environ.copy()
    env["APPDATA"] = appdata
    subprocess.run(
        [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
         "--script", "res://tests/test_browser_tv.gd", "--", str(archive)],
        env=env,
        check=True,
        timeout=60,
    )
