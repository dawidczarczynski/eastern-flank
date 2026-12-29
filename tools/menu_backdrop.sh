#!/usr/bin/env bash
# Draws the theatre map behind the main menu (assets/menu/theatre_map.jpg, 2400x1677) from the data of
# the operational map (tools/menu_map/draw.py) with a headless Chromium. Run it after the operational
# map was imported again, look at the picture and commit it.
# Usage: tools/menu_backdrop.sh [out.jpg]
#   CHROME=<path> picks the browser; without it the headless shell of Playwright or an installed
#   chromium / google-chrome is used. Exit 2: no browser.
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
out="$(realpath -m "${1:-$project_dir/assets/menu/theatre_map.jpg}")"
chrome="${CHROME:-}"
if [[ -z "$chrome" ]]; then
	for candidate in "$HOME"/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell \
		"$(command -v chromium || true)" "$(command -v google-chrome || true)"; do
		[[ -x "$candidate" ]] && chrome="$candidate"
	done
fi
if [[ -z "$chrome" ]]; then
	echo "ERROR: no Chromium found; set CHROME=<path>" >&2
	exit 2
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
size="$(python3 "$project_dir/tools/menu_map/draw.py" "$work")"
"$chrome" --headless --no-sandbox --hide-scrollbars --allow-file-access-from-files \
	--screenshot="$work/map.png" --window-size="$size" "file://$work/map.html" 2>/dev/null
[[ -s "$work/map.png" ]] || { echo "ERROR: the browser drew nothing" >&2; exit 1; }
GODOT="${GODOT:-godot}"
[[ -x "$HOME/.local/bin/godot" ]] && ! command -v "$GODOT" >/dev/null 2>&1 && GODOT="$HOME/.local/bin/godot"
"$GODOT" --headless --path "$project_dir" --script res://tools/menu_map/to_jpg.gd -- "$work/map.png" "$out" >/dev/null 2>&1
echo "Menu map: $out ($size)"
