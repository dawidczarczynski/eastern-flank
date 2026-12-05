#!/usr/bin/env bash
# Colour statistics of the reference photos (TASK-250a, tools/reference_colours_main.gd): measures
# the regions of docs/design/reference/regions.json, prints HSV percentiles per region and per crop
# kind, writes docs/design/reference/measured.json (read by tests/unit/test_crop_palette.gd) and
# overlay PNGs with the measured rectangles into .screenshots/reference/.
# Usage: tools/reference_colours.sh [<dir with the linked-only photos, named as their "cache">]
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi
extra=()
if [[ $# -gt 0 ]]; then
	extra=("$(realpath "$1")")
fi
"$GODOT" --headless --path . --script res://tools/reference_colours_main.gd -- "${extra[@]}" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
