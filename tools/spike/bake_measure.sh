#!/usr/bin/env bash
# TASK-272a measurement (throwaway): bake cost and size per layer of one battle cut, headless.
# Usage: tools/spike/bake_measure.sh <suwalki_battle|contact_battle> [--formats]
# Prints a `MEASURE {json}` line (the numbers of docs/adr/0044-map-bake-at-import.md's appendix).
set -uo pipefail
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi
"$GODOT" --headless --path . --script res://tools/spike/bake_measure_main.gd -- "$@" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
