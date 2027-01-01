#!/usr/bin/env bash
# Memory of several battles in one process (TASK-329, tools/memory_loop.gd): one line after each
# battle is shown and after it is left. The video memory of the `left` lines must stay level from
# the first battle on. Windows Godot (the target GPU); waits for other render tools.
# Usage: tools/memory_loop.sh [scenario ...]    default: suwalki_battle four times
#   MEMORY_DETAIL=1 also lists the objects that outlived their battle (tools/memory_loop.gd)
#   LOAD_FULL=1 builds every chunk ring on the loading screen (default 0, as the game does)
set -uo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tools/windows_godot.sh
source tools/windows_godot.sh
project_dir="$PWD"
export MEMORY_LOOP LOAD_FULL="${LOAD_FULL:-0}"
MEMORY_LOOP="$(
	IFS=,
	echo "$*"
)"
godot_win="$(pick_windows_godot windows)" || exit 127
acquire_render_lock "$project_dir" || exit $?
if import_needed "$project_dir"; then
	timeout 180 "${GODOT:-godot}" --headless --path . --import >/dev/null 2>&1 && mark_imported "$project_dir"
fi
mirror="$(windows_mirror_dir)" && sync_windows_mirror "$project_dir" "$mirror" || exit 1
out="$(mktemp)"
err="$(mktemp)"
trap 'rm -f "$out" "$err"' EXIT
GODOT_WIN_ENV="MEMORY_LOOP MEMORY_DETAIL LOAD_FULL EF_MOOD" run_windows_godot "$godot_win" "${MEMORY_TIME_LIMIT:-400}" \
	"$out" "$err" "$mirror" --resolution 1280x720 --script res://tools/memory_loop.gd -- --quality=ultra
status=$?
grep -E "^(MEMORY|LEAK)" "$out"
grep -E "SCRIPT ERROR|Parse Error" -A3 "$err" >&2
[[ $status -eq 124 ]] && echo "ERROR: timed out" >&2 && exit 124
grep -q "^MEMORY.*left" "$out"
