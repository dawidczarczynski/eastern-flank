#!/usr/bin/env bash
# TASK-272a spike (throwaway; ADR 0044): bakes ONE tile of the `buildings` (LOD1) chunk layer of a
# small Suwalki cut with headless Godot (tools/spike/bake_spike_main.gd), reads it back and
# compares it with a live build ("identical to live build"), then shows the stale check: a
# simulated edit of a generator source and of a style .tres must report a mismatch.
# Output: Godot's user://bake_spike/ (outside the repository). Not wired into the game.
# Usage: tools/spike/bake_spike.sh        Exit: 0 all as expected, 1 a step failed, 127 no Godot.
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
run() {
	"$GODOT" --headless --path . --script res://tools/spike/bake_spike_main.gd -- "$@" 2>&1 |
		grep -vE "^Godot Engine|^$"
	return "${PIPESTATUS[0]}"
}
failed=0
echo "== bake"
out="$(run bake)"
echo "$out"
grep -q "^Bake: " <<<"$out" || failed=1
echo "== load back and compare with a live build"
out="$(run verify)"
echo "$out"
grep -q "^identical to live build$" <<<"$out" || failed=1
echo "== stale check: simulated edit of a generator source (building_mass.gd)"
out="$(SPIKE_STALE=src/presentation/buildings/building_mass.gd run verify)"
echo "$out"
grep -q "^Stale bake:" <<<"$out" || { echo "expected a mismatch"; failed=1; }
echo "== stale check: simulated edit of style data (building_styles.tres)"
out="$(SPIKE_STALE=data/buildings/building_styles.tres run verify)"
echo "$out"
grep -q "^Stale bake:" <<<"$out" || { echo "expected a mismatch"; failed=1; }
exit "$failed"
