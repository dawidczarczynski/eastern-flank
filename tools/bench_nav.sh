#!/usr/bin/env bash
# Times the reachable-area search of NavGrid, native against GDScript (tools/bench_nav.gd, TASK-298).
# Usage: tools/bench_nav.sh [--windows]   (default: the Linux Godot)
# Exit codes: 0 ok, 1 no result or the two searches differ, 2 invalid arguments, 127 no Godot found.
set -uo pipefail
cd "$(dirname "$0")/.."
source tools/windows_godot.sh
GODOT="${GODOT:-godot}"
log="$(mktemp)"
trap 'rm -f "$log" "$log.err"' EXIT
case "${1:-}" in
	"") "$GODOT" --headless --path . --script res://tools/bench_nav.gd >"$log" 2>&1 ;;
	--windows)
		console="$(pick_windows_godot windows)" || exit 127
		mirror="$(windows_mirror_dir)" && sync_windows_mirror "$PWD" "$mirror" || exit 1
		run_windows_godot "$console" 300 "$log" "$log.err" "$mirror" \
			--headless --script res://tools/bench_nav.gd
		;;
	*)
		echo "Usage: tools/bench_nav.sh [--windows]" >&2
		exit 2
		;;
esac
grep "^BENCH" "$log" || {
	tail -20 "$log" >&2
	exit 1
}
! grep -q "^BENCH DIFFERENT" "$log"
