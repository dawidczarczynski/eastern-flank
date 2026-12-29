#!/usr/bin/env bash
# Draws the HUD v4 unit drawings (TASK-346b, ADR 0057) from the game's own unit models into
# assets/ui/unit_drawings/: <unit id>_side.webp (100 px per metre) and <unit id>_three_quarter.webp,
# transparent, in the blue of NATO (the red of Russia is made in the game). Also writes a contact
# sheet to .screenshots/unit_drawings.png. A picture that did not change is not written again.
# Usage: tools/unit_drawings.sh [unit id ...]   (no ids: every unit in data/units)
# Exit codes: 0 done, 1 failure, 2 unknown unit, 124 timeout (UNIT_DRAWINGS_TIME_LIMIT, 300 s),
# 127 Godot not found. Needs a GPU window like tools/render_unit.sh (Windows Godot under WSL).
set -uo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
# shellcheck source=tools/windows_godot.sh
source tools/windows_godot.sh

godot_win="$(pick_windows_godot "")" || exit 127
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null 2>&1 || GODOT="$HOME/.local/bin/godot"
limit="${UNIT_DRAWINGS_TIME_LIMIT:-300}"
out="$project_dir/assets/ui/unit_drawings"
mkdir -p "$out" .screenshots
touch .screenshots/.gdignore
acquire_render_lock "$project_dir" || exit $?
"$GODOT" --headless --path . --import >/dev/null 2>&1 # refreshes the class cache

output="$(mktemp)"
errors="$(mktemp)"
trap 'rm -f "$output" "$errors"' EXIT
script=(--resolution 640x360 --script res://tools/unit_drawings.gd --)
if [[ -n "$godot_win" ]]; then
	run_windows_godot "$godot_win" "$limit" "$output" "$errors" "$project_dir" "${script[@]}" \
		"--out=$(wslpath -w "$out")" "--sheet=$(wslpath -w "$project_dir/.screenshots")\\unit_drawings.png" "$@"
	status=$?
else
	timeout "$limit" "$GODOT" --path . "${script[@]}" "--out=$out" \
		"--sheet=$project_dir/.screenshots/unit_drawings.png" "$@" >"$output" 2>"$errors"
	status=$?
fi
grep -E "^(Drawing|Sheet|Unit drawings)" "$output"
if grep -qE "SCRIPT ERROR|Parse Error|SHADER ERROR|Failed to load script|^ERROR: unit" "$errors"; then
	grep -E -A3 "SCRIPT ERROR|Parse Error|SHADER ERROR|Failed to load script|^ERROR: unit" "$errors" >&2
	((status == 0)) && status=1
fi
if ((status == 0)) && ! grep -q ", 0 files changed" "$output"; then
	"$GODOT" --headless --path . --import >/dev/null 2>&1 # new pictures get their .import files
fi
exit "$status"
