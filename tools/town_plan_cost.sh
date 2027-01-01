#!/usr/bin/env bash
# Plan time of the town's chunk layers (TASK-315, TASK-318, tools/town_plan_cost.gd): average, worst
# and the chunks over 20 ms, cold and warm, and a hash of the plans (an optimisation keeps it).
# Windows Godot, contact battle; waits for other render tools. Usage: tools/town_plan_cost.sh
#   TOWN_PLAN_CHUNKS=<n> chunks per layer, from the town's middle outwards (default 200)
#   TOWN_PLAN_PARTS=1 times what the furniture chunks share (road segments, villages, yards) apart
#   TOWN_PLAN_AHEAD=1 chooses the whole map ahead first (TownAhead), as the game does when idle
set -uo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tools/windows_godot.sh
source tools/windows_godot.sh
project_dir="$PWD"
export TOWN_PLAN_CHUNKS="${TOWN_PLAN_CHUNKS:-}" LOAD_FULL=0 TOWN_AHEAD=0
godot_win="$(pick_windows_godot windows)" || exit 127
acquire_render_lock "$project_dir" || exit $?
if import_needed "$project_dir"; then
	timeout 180 "${GODOT:-godot}" --headless --path . --import >/dev/null 2>&1 && mark_imported "$project_dir"
fi
mirror="$(windows_mirror_dir)" && sync_windows_mirror "$project_dir" "$mirror" || exit 1
out="$(mktemp)"
err="$(mktemp)"
trap 'rm -f "$out" "$err"' EXIT
GODOT_WIN_ENV="TOWN_PLAN_PARTS TOWN_PLAN_CHUNKS TOWN_PLAN_AHEAD LOAD_FULL TOWN_AHEAD" run_windows_godot "$godot_win" "300" \
	"$out" "$err" "$mirror" --resolution 1280x720 --script res://tools/town_plan_cost.gd -- --quality=ultra
status=$?
grep -E "^TOWN PLAN" "$out"
grep -E "SCRIPT ERROR|Parse Error" -A3 "$err" >&2
[[ $status -eq 124 ]] && echo "ERROR: timed out" >&2 && exit 124
grep -q "^TOWN PLAN" "$out"
