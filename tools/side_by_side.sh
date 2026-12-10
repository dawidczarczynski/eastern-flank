#!/usr/bin/env bash
# Before / after screenshot pairs side by side in one PNG (tools/side_by_side_main.gd): before on the
# left, after on the right, the same view. Hand these to the human for every visual change.
# Usage: tools/side_by_side.sh <out.png> <before.png> <after.png> [<out> <before> <after> ...]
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
[[ $# -gt 0 && -n "${1:-}" ]] && mkdir -p "$(dirname "$1")"
for arg in "$@"; do
	paths+=("$(realpath -m "$arg")")
done
"$GODOT" --headless --path . --script res://tools/side_by_side_main.gd -- "${paths[@]}" 2>&1 |
	grep -vE "^Godot Engine|^$"
exit "${PIPESTATUS[0]}"
