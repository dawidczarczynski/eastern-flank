#!/usr/bin/env bash
# Draws the small pictures of the Skirmish page's place list (TASK-358) from the tactical layer into
# assets/ui/skirmish_places/<place id>.webp (tools/skirmish_places_main.gd). Run it after a new place
# in data/battle/skirmish.tres, a new import of the map or new minimap colours. An unchanged picture
# is not written again. Headless, a few seconds.
# Usage: tools/skirmish_places.sh
# Exit codes: 0 ok, 1 a place that failed, 127 Godot not found.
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
mkdir -p assets/ui/skirmish_places
"$GODOT" --headless --path . --script res://tools/skirmish_places_main.gd 2>&1 |
	grep -vE "^Godot Engine|^$"
status="${PIPESTATUS[0]}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 # new pictures get their .import files
exit "$status"
