#!/usr/bin/env bash
# Builds Eva Creator release assets locally into build/release/v<version>/.
# Does NOT publish, tag or push anything.
#
# Usage: tools/make_release.sh <version> [stable|dev]
#   <version>  semantic version without "v", e.g. 0.2.0 or 0.3.0-dev.1
#   channel    defaults to "dev" for prerelease versions (with "-"), otherwise "stable"
# Env: GODOT (default: godot) — Godot 4.7.x editor binary with export templates installed.
set -euo pipefail

usage() {
	sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
	exit 2
}

VERSION="${1:-}"
[[ -n "$VERSION" ]] || usage
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
	echo "error: invalid version '$VERSION' (expected X.Y.Z or X.Y.Z-suffix)" >&2
	exit 2
fi
CHANNEL="${2:-}"
if [[ -z "$CHANNEL" ]]; then
	if [[ "$VERSION" == *-* ]]; then CHANNEL="dev"; else CHANNEL="stable"; fi
fi
if [[ "$CHANNEL" != "stable" && "$CHANNEL" != "dev" ]]; then
	echo "error: channel must be 'stable' or 'dev'" >&2
	exit 2
fi

cd "$(dirname "$0")/.."
ROOT="$PWD"
GODOT="${GODOT:-godot}"
TAG="v$VERSION"
OUT="$ROOT/build/release/$TAG"
STAGE="$ROOT/build/release/.stage-$TAG"

GODOT_VERSION="$("$GODOT" --version | head -n1 | python3 -c 'import re,sys;m=re.match(r"(\d+)\.(\d+)(?:\.(\d+))?",sys.stdin.read().strip());print(f"{m[1]}.{m[2]}.{m[3] or 0}") if m else sys.exit(1)')"
LAUNCHER_VERSION="$(sed -n 's/^const LAUNCHER_VERSION: String = "\(.*\)"$/\1/p' launcher/scripts/launcher_config.gd)"
[[ -n "$LAUNCHER_VERSION" ]] || { echo "error: LAUNCHER_VERSION not found" >&2; exit 1; }

echo "Eva Creator $TAG ($CHANNEL), Godot $GODOT_VERSION, launcher $LAUNCHER_VERSION"
rm -rf "$OUT" "$STAGE"
mkdir -p "$OUT" "$STAGE"/{linux,windows,launcher-linux,launcher-windows}
trap 'rm -rf "$STAGE"' EXIT

export_preset() { # <project dir> <preset> <output>
	local log="$STAGE/export.log"
	if ! "$GODOT" --headless --path "$1" --export-release "$2" "$3" >"$log" 2>&1 || [[ ! -s "$3" ]]; then
		echo "error: export '$2' of $1 failed:" >&2
		tail -n 20 "$log" >&2
		exit 1
	fi
	if grep -qE "SCRIPT ERROR|Parse Error" "$log"; then
		echo "error: script errors during export '$2' of $1:" >&2
		grep -E "SCRIPT ERROR|Parse Error" "$log" >&2
		exit 1
	fi
	echo "  exported $2 -> ${3#"$ROOT"/}"
}

echo "Exporting editor..."
export_preset "$ROOT" "Linux" "$STAGE/linux/eva-creator.x86_64"
export_preset "$ROOT" "Windows Desktop" "$STAGE/windows/eva-creator.exe"

echo "Exporting launcher..."
"$GODOT" --headless --path "$ROOT/launcher" --import >/dev/null 2>&1 || true
export_preset "$ROOT/launcher" "Linux" "$STAGE/launcher-linux/eva-creator-launcher.x86_64"
export_preset "$ROOT/launcher" "Windows Desktop" "$STAGE/launcher-windows/eva-creator-launcher.exe"

echo "Smoke-checking exported editor pck (CSV importer)..."
SMOKE_OUT="$STAGE/smoke.story.json"
smoke="$(cd "$STAGE" && timeout 120 "$GODOT" --headless --main-pack "$STAGE/linux/eva-creator.pck" \
	--script res://scripts/importer/cli_import_csv.gd -- "$ROOT/samples/demo_story.csv" "$SMOKE_OUT" 2>&1 || true)"
if ! grep -q "errors=0" <<<"$smoke"; then
	echo "error: exported pck failed the CSV import smoke check:" >&2
	tail -n 5 <<<"$smoke" >&2
	exit 1
fi

echo "Packaging..."
MTIME="$(git log -1 --format=%ct 2>/dev/null || date +%s)"
python3 - "$ROOT" "$STAGE" "$OUT" "$VERSION" "$CHANNEL" "$GODOT_VERSION" "$LAUNCHER_VERSION" "$MTIME" <<'PY'
import hashlib
import json
import shutil
import sys
import tarfile
import zipfile
from pathlib import Path

root, stage, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
version, channel, godot_version, launcher_version = sys.argv[4:8]
mtime = int(sys.argv[8])
tag = f"v{version}"
docs = [root / "LICENSE", root / "README.md"]


def pack_tar(archive: Path, folder: str, files: list[Path], executable: str) -> None:
    with tarfile.open(archive, "w:gz", format=tarfile.PAX_FORMAT) as tar:
        dir_info = tarfile.TarInfo(folder)
        dir_info.type, dir_info.mode, dir_info.mtime = tarfile.DIRTYPE, 0o755, mtime
        tar.addfile(dir_info)
        for path in files:
            info = tarfile.TarInfo(f"{folder}/{path.name}")
            info.size, info.mtime = path.stat().st_size, mtime
            info.mode = 0o755 if path.name == executable else 0o644
            with path.open("rb") as handle:
                tar.addfile(info, handle)


def pack_zip(archive: Path, folder: str, files: list[Path]) -> None:
    stamp = (1980, 1, 1, 0, 0, 0)
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for path in files:
            info = zipfile.ZipInfo(f"{folder}/{path.name}", stamp)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            zf.writestr(info, path.read_bytes())


linux_folder = f"eva-creator-{tag}-linux-x86_64"
windows_folder = f"eva-creator-{tag}-windows-x86_64"
assets = {
    "pck_asset": f"eva-creator-{tag}.pck",
    "linux_asset": f"{linux_folder}.tar.gz",
    "windows_asset": f"{windows_folder}.zip",
    "launcher_linux_asset": "eva-creator-launcher-linux-x86_64.tar.gz",
    "launcher_windows_asset": "eva-creator-launcher-windows-x86_64.zip",
}

lin, win = stage / "linux", stage / "windows"
pack_tar(out / assets["linux_asset"], linux_folder,
         [lin / "eva-creator.x86_64", lin / "eva-creator.pck", *docs], "eva-creator.x86_64")
pack_zip(out / assets["windows_asset"], windows_folder,
         [win / "eva-creator.exe", win / "eva-creator.pck", *docs])
shutil.copyfile(lin / "eva-creator.pck", out / assets["pck_asset"])

llin, lwin = stage / "launcher-linux", stage / "launcher-windows"
pack_tar(out / assets["launcher_linux_asset"], "eva-creator-launcher-linux-x86_64",
         [llin / "eva-creator-launcher.x86_64", llin / "eva-creator-launcher.pck", *docs],
         "eva-creator-launcher.x86_64")
pack_zip(out / assets["launcher_windows_asset"], "eva-creator-launcher-windows-x86_64",
         [lwin / "eva-creator-launcher.exe", lwin / "eva-creator-launcher.pck", *docs])

meta = {
    "version": version,
    "tag": tag,
    "channel": channel,
    "godot_version": godot_version,
    "schema_version": 1,
    "pck_asset": assets["pck_asset"],
    "linux_asset": assets["linux_asset"],
    "windows_asset": assets["windows_asset"],
    "launcher_version": launcher_version,
    "launcher_linux_asset": assets["launcher_linux_asset"],
    "launcher_windows_asset": assets["launcher_windows_asset"],
}
(out / "release-meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

lines = []
for path in sorted(p for p in out.iterdir() if p.is_file() and p.name != "SHA256SUMS"):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    lines.append(f"{digest}  {path.name}\n")
(out / "SHA256SUMS").write_text("".join(lines), encoding="utf-8")
PY

echo "Release assets in ${OUT#"$ROOT"/}:"
(cd "$OUT" && ls -l --block-size=K | tail -n +2 && sha256sum -c SHA256SUMS --quiet && echo "SHA256SUMS: OK")
echo "Not published. Upload the assets above to a GitHub release $TAG manually."
