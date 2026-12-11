#!/usr/bin/env bash
# Converts the text chunk_<cx>_<cy>.tres of a tactical layer folder to binary .res
# (tools/layer_to_res_main.gd); run it after tools/import_map.py --profile=layer.
# Usage: tools/layer_to_res.sh <layer folder>   e.g. tools/layer_to_res.sh data/maps/suwalki_tactical
# Exit codes: 0 ok, 2 invalid arguments or a chunk that failed, 127 Godot not found.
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
if [[ $# -ne 1 ]]; then
	echo "Usage: tools/layer_to_res.sh <layer folder>" >&2
	exit 2
fi
folder="$1"
[[ "$folder" == res://* ]] || folder="$(realpath -m "$folder")"
"$GODOT" --headless --path . --script res://tools/layer_to_res_main.gd -- "$folder" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
