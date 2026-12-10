#!/usr/bin/env bash
# Look numbers of battle shots (TASK-253a, tools/look_stats.gd): per band (sky, terrain, far third,
# near third) mean luma, std-dev (contrast), 5th / 95th percentile, saturation and hue.
# Usage: tools/look_stats.sh <shot.png> [<shot.png> ...]
# Exit codes: 0 ok, 2 invalid arguments, 127 Godot not found.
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
"$GODOT" --headless --path . --script res://tools/look_stats_main.gd -- "${paths[@]}" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
