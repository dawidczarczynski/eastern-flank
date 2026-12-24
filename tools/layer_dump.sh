#!/usr/bin/env bash
# Writes what tools/import_map.py --town-ground-only needs from the binary chunks of a tactical
# layer into a folder (tools/layer_dump_main.gd): land cover, buildings, road way ids, town ground.
# Usage: tools/layer_dump.sh <layer folder> <output folder>
# Exit codes: 0 ok, 2 invalid arguments or a chunk that failed, 127 Godot not found.
set -uo pipefail
if [[ $# -ne 2 ]]; then
	echo "Usage: tools/layer_dump.sh <layer folder> <output folder>" >&2
	exit 2
fi
folder="$1"
[[ "$folder" == res://* ]] || folder="$(realpath -m "$folder")"
out="$(realpath -m "$2")"
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi
mkdir -p "$out"
"$GODOT" --headless --path . --script res://tools/layer_dump_main.gd -- "$folder" "$out" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
