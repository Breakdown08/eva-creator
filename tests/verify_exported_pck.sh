#!/usr/bin/env bash
# Exports the Linux build and runs the CSV importer from the exported .pck.
# Catches export-only regressions (binary-tokenized GDScript) invisible to source-mode suites.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p build/linux
"$GODOT" --headless --path . --export-release "Linux" build/linux/eva-creator.x86_64 >/dev/null 2>&1
SRC="$PWD/samples/demo_story.csv"
printf '\xef\xbb\xbf' > "$TMP/bom.csv" && cat "$SRC" >> "$TMP/bom.csv"
python3 -c "import csv,sys;r=list(csv.reader(open(sys.argv[1],encoding='utf-8')));csv.writer(open(sys.argv[2],'w',encoding='utf-8',newline=''),quoting=csv.QUOTE_ALL,lineterminator='\n').writerows(r)" "$SRC" "$TMP/quoted.csv"
fail=0
for f in "$SRC" "$TMP/bom.csv" "$TMP/quoted.csv"; do
	out="$(cd "$TMP" && timeout 120 "$GODOT" --headless --main-pack "$OLDPWD/build/linux/eva-creator.pck" \
		--script res://scripts/importer/cli_import_csv.gd -- "$f" "$TMP/out.story.json" 2>&1 || true)"
	if grep -q "errors=0" <<<"$out"; then echo "PASS  $(basename "$f")"; else echo "FAIL  $(basename "$f")"; echo "$out" | tail -3; fail=1; fi
done
exit $fail
