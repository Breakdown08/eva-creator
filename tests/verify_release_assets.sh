#!/usr/bin/env bash
# End-to-end check of locally built release assets (tools/make_release.sh) through the launcher:
# serves build/release/v<version>/ on 127.0.0.1 with a fake Releases API response, then the
# launcher shipped in the release runs its suites from the exported pck, installs the editor (pck-only and full archive) and boots it.
# Usage: tests/verify_release_assets.sh <version>
set -euo pipefail
VERSION="${1:?usage: tests/verify_release_assets.sh <version>}"
cd "$(dirname "$0")/.."
ROOT="$PWD"
GODOT="${GODOT:-godot}"
TAG="v$VERSION"
DIR="$ROOT/build/release/$TAG"
[[ -f "$DIR/release-meta.json" ]] || { echo "error: $DIR not built (run tools/make_release.sh $VERSION)" >&2; exit 1; }
TMP="$(mktemp -d)"
SERVER_PID=""
cleanup() { [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT

(cd "$DIR" && sha256sum -c SHA256SUMS --quiet)
echo "PASS  SHA256SUMS"

tar -xzf "$DIR/eva-creator-launcher-linux-x86_64.tar.gz" -C "$TMP"
RUNNER="$TMP/eva-creator-launcher-linux-x86_64/eva-creator-launcher.x86_64"
[[ -x "$RUNNER" ]] || { echo "FAIL  launcher binary missing or not executable"; exit 1; }
echo "PASS  launcher archive layout"

# Launcher logic from the exported (binary-tokenized) pck, fixtures and test scripts from source.
LPCK="$TMP/eva-creator-launcher-linux-x86_64/eva-creator-launcher.pck"
for suite in test_launcher_logic test_launcher_scene_smoke; do
	out="$(cd "$TMP" && timeout 120 "$GODOT" --headless --main-pack "$LPCK" \
		--script "$ROOT/launcher/tests/$suite.gd" -- "--fixtures=$ROOT/launcher/tests/fixtures" 2>&1 || true)"
	if grep -q "PASSED" <<<"$out"; then echo "PASS  exported launcher pck: $suite"; else echo "FAIL  $suite"; tail -5 <<<"$out"; exit 1; fi
done

PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')"
mkdir -p "$TMP/www"
cp "$DIR"/* "$TMP/www/"
python3 - "$TMP/www" "$TAG" "$PORT" <<'PY'
import json, sys
from pathlib import Path
www, tag, port = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
assets = [{"name": p.name, "browser_download_url": f"http://127.0.0.1:{port}/{p.name}"}
          for p in sorted(www.iterdir()) if p.is_file()]
release = {"tag_name": tag, "name": f"Eva Creator {tag}", "body": "local check", "draft": False,
           "prerelease": "-" in tag, "published_at": "2099-01-01T00:00:00Z", "assets": assets}
(www / "releases.json").write_text(json.dumps([release]), encoding="utf-8")
PY
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$TMP/www" >/dev/null 2>&1 &
SERVER_PID=$!
for _ in $(seq 50); do curl -sf "http://127.0.0.1:$PORT/releases.json" >/dev/null && break; sleep 0.1; done

fail=0
for mode in "" "--force-full"; do
	out="$(cd "$TMP" && timeout 300 "$GODOT" --headless --main-pack "$LPCK" \
		--script "$ROOT/launcher/tests/live_github_check.gd" -- \
		"--api=http://127.0.0.1:$PORT/releases.json" "--tag=$TAG" "--runner=$RUNNER" $mode 2>&1 || true)"
	if grep -q "LIVE GITHUB CHECK PASSED" <<<"$out"; then
		echo "PASS  shipped launcher pck: install + boot ${mode:-(pck-only)}"
	else
		echo "FAIL  install + boot ${mode:-(pck-only)}"
		grep -E "FAIL|ERROR" <<<"$out" | head -10
		fail=1
	fi
done
exit $fail
