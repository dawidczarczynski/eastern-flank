#!/usr/bin/env bash
# Before / after screenshots by tiles (TASK-235, tools/tile_compare.gd): the mean luminance of every
# 64 x 64 pixel tile may differ by less than 2 % of full white. One line per pair:
# "<before> vs <after>: ok|DIFFERS: max tile difference X % at tile (c, r), mean Y %, N of M tiles >= 2 %".
# Usage: tools/tile_compare.sh <before.png> <after.png> [<before.png> <after.png> ...]
# Exit codes: 0 every pair within, 1 a pair differs, 2 invalid arguments, 127 Godot not found.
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
paths=()
for arg in "$@"; do
	paths+=("$(realpath "$arg")")
done
"$GODOT" --headless --path . --script res://tools/tile_compare_main.gd -- "${paths[@]}" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
