import argparse
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parent
source = root / "mods-unpacked" / "RoadMedia-SharedPlayer"
target = root / "native" / "godot-wry" / "target"
native_binary = target / "release" / "godot_wry.dll"

parser = argparse.ArgumentParser()
parser.add_argument("--browser-tv", action="store_true")
parser.add_argument("--output", type=Path, help="Write the ZIP to a different path")
args = parser.parse_args()

# --browser-tv builds a separate local test package with the capture prototype.
browser_tv = args.browser_tv
output = root / "RoadMedia-SharedPlayer.zip"
if browser_tv:
    output = root / "dev-build" / "RoadMedia-SharedPlayer.zip"
    native_binary = target / "capture-prototype" / "release" / "godot_wry.dll"
if args.output:
    output = args.output.resolve()
output.parent.mkdir(parents=True, exist_ok=True)

if not native_binary.is_file():
    raise SystemExit("Build the native WebView extension before packaging.")

# Rust embeds source paths, which would reveal the builder's account and folders.
binary = native_binary.read_bytes().lower()
for private in (Path.home(), root):
    if any(text.lower().encode() in binary for text in (str(private), private.as_posix())):
        raise SystemExit(f"{native_binary.name} contains {private}; rebuild it as described in README.md.")

with ZipFile(output, "w", ZIP_DEFLATED) as archive:
    for path in sorted(source.rglob("*")):
        if path.is_file() and path.suffix in {".gd", ".json", ".gdextension", ".ogv"}:
            archive.write(path, path.relative_to(root).as_posix())
    if browser_tv:
        for path in (root / "dev" / "browser_tv_test.gd",
                     root / "dev" / "tv_model_youtube.gd",
                     root / "tests" / "browser_capture_stream.gd",
                     root / "tests" / "fixtures" / "browser-test.mp4"):
            archive.write(path, f"mods-unpacked/RoadMedia-SharedPlayer/{path.name}")
    archive.write(native_binary, "mods-unpacked/RoadMedia-SharedPlayer/native/godot_wry.dll")
    archive.write(root / "native" / "godot-wry" / "LICENSE",
                  "mods-unpacked/RoadMedia-SharedPlayer/native/LICENSE-godot-wry.txt")
    archive.write(root / "native" / "wry-local" / "LICENSE-MIT",
                  "mods-unpacked/RoadMedia-SharedPlayer/native/LICENSE-wry.txt")
    archive.write(root / "native" / "godot-wry" / "LICENSE-godot-rust.txt",
                  "mods-unpacked/RoadMedia-SharedPlayer/native/LICENSE-godot-rust.txt")
    archive.write(root / "native" / "godot-wry" / "Cargo.lock",
                  "mods-unpacked/RoadMedia-SharedPlayer/native/Cargo.lock")

print(f"Created {output}")
