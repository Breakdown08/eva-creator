#!/usr/bin/env bash
# Renders the Eva Creator icon from the SVG masters in assets/icon/ into PNGs:
#   launcher/assets/icons/eva-creator-<size>.png  (16 32 48 64 128 256 512; launcher window + menu entry)
#   assets/icon/eva-creator-128.png               (editor window icon)
# 16-48 px come from eva-creator-small.svg (thicker lines), 64 px and up from eva-creator.svg.
# Needs rsvg-convert or ImageMagick (`magick`) with SVG support. Output carries no timestamps.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="assets/icon"
OUT="launcher/assets/icons"
mkdir -p "$OUT"

render() { # <svg> <size> <png>
	local tmp="$3.tmp.png"
	if command -v rsvg-convert >/dev/null 2>&1; then
		rsvg-convert -w "$2" -h "$2" -o "$tmp" "$1"
	else
		# The masters are 512x512 at 96 dpi, so this density renders exactly <size> px.
		magick -background none -density "$((96 * $2 / 512))" "$1" "PNG32:$tmp"
	fi
	magick "$tmp" -strip -define png:exclude-chunks=date,time "PNG32:$3"
	rm -f "$tmp"
}

for size in 16 32 48 64 128 256 512; do
	svg="$SRC/eva-creator.svg"
	((size <= 48)) && svg="$SRC/eva-creator-small.svg"
	render "$svg" "$size" "$OUT/eva-creator-$size.png"
	echo "  $OUT/eva-creator-$size.png"
done
# Window icons stay at 128 px: a 256 px _NET_WM_ICON exceeds the request size of some X servers
# (Xvfb) and Godot then leaves the window without an icon.
cp "$OUT/eva-creator-128.png" "$SRC/eva-creator-128.png"
echo "  $SRC/eva-creator-128.png"
