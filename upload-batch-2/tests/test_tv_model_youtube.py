import os
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) not in (3, 4, 5):
    raise SystemExit(
        "Usage: python tests/test_tv_model_youtube.py <godot-console.exe> <surge-address> "
        "[frame.png [video-id]]"
    )

root = Path(__file__).resolve().parent.parent
archive = root / "dev-build" / "RoadMedia-SharedPlayer.zip"
if not archive.is_file():
    raise SystemExit("Run python package.py --browser-tv first.")

with tempfile.TemporaryDirectory(prefix="roadmedia-model-", ignore_cleanup_errors=True) as appdata:
    env = os.environ.copy()
    env["APPDATA"] = appdata
    subprocess.run(
        [sys.argv[1], "--path", str(root), "--rendering-method", "gl_compatibility",
         "--script", "res://tests/test_tv_model_youtube.gd", "--", str(archive), *sys.argv[2:]],
        env=env,
        check=True,
        timeout=90,
    )
