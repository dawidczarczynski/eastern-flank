#!/usr/bin/env bash
# The map-border seam as a number (TASK-228, TASK-204 criterion): mean luminance / hue of 32 px
# strips on each side of the playable border in battle shots, per window of ~160 px of visible
# border and per view. PASS = the strips' mean luminance differs by <= 10 %, or by at most 6 % more than the
# landscape's natural contrast next to the border (TASK-300).
# Usage: tools/border_seam.sh [--out=DIR] [--views=east_5,south_12,...]   render + measure (Suwalki)
#        tools/border_seam.sh --measure <shot.png> [...]                   measure existing shots
#   Render mode: one tools/screenshot.sh run (SCREENSHOT_SHOTS=at:..., SCREENSHOT_BORDER=1,
#   clouds and wind frozen) of east (52, 17, yaw -90), south (26, 35.5, 180) and SE corner
#   (52, 35.5, -135) at camera distance 5, 12 and 24 (TASK-204 views; --views picks some);
#   shots and `.border.json` files land in DIR (default .screenshots/border_seam).
#   Extra screenshot.sh options (e.g. --linux) pass through after "--".
# Exit codes: 0 every measured view passes, 1 a view fails (or no view measured), 2 bad arguments,
#             otherwise the failing tools/screenshot.sh exit code, 127 Godot not found.
set -uo pipefail
caller_dir="$PWD"
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi

measure() {
	local paths=()
	for p in "$@"; do paths+=("$(cd "$caller_dir" && realpath "$p")"); done
	"$GODOT" --headless --path . --script res://tools/border_seam_main.gd -- "${paths[@]}" 2>&1 |
		grep -v "^Godot Engine\|^$"
	return "${PIPESTATUS[0]}"
}

if [[ "${1:-}" == "--measure" ]]; then
	shift
	[[ $# -gt 0 ]] || { echo "Usage: tools/border_seam.sh --measure <shot.png> [...]" >&2; exit 2; }
	measure "$@"
	exit $?
fi

out=".screenshots/border_seam"
views="east_5,east_12,east_24,south_5,south_12,south_24,corner_5,corner_12,corner_24"
pass=()
for arg in "$@"; do
	case "$arg" in
	--out=*) out="${arg#--out=}" ;;
	--views=*) views="${arg#--views=}" ;;
	--) ;;
	*) pass+=("$arg") ;;
	esac
done
declare -A focus=([east]="52;17;-90" [south]="26;35.5;180" [corner]="52;35.5;-135")
shots=()
files=()
IFS=',' read -ra list <<<"$views"
for v in "${list[@]}"; do
	name="${v%_*}"
	dist="${v##*_}"
	if [[ -z "${focus[$name]:-}" || ! "$dist" =~ ^[0-9.]+$ ]]; then
		echo "ERROR: bad view '$v' (east|south|corner _ <distance>)" >&2
		exit 2
	fi
	at="${focus[$name]};$dist"
	shots+=("at:$at")
	files+=("$out/shot_at_${at//;/_}.png")
done
mkdir -p "$out"
rm -f "$out"/shot_at_*.png "$out"/shot_at_*.border.json
SCREENSHOT_SCENARIO="${SCREENSHOT_SCENARIO:-suwalki_battle}" SCREENSHOT_BORDER=1 \
	SCREENSHOT_FREEZE_CLOUDS=1 SCREENSHOT_FREEZE_WIND=1 SCREENSHOT_MIN_DISTANCE=0.05 \
	SCREENSHOT_TIME_LIMIT="${SCREENSHOT_TIME_LIMIT:-240}" \
	SCREENSHOT_SHOTS="$(IFS=,; echo "${shots[*]}")" \
	tools/screenshot.sh "$out/shot.png" "${pass[@]}" 2>&1 | grep -E "Screenshot saved|Border saved|ERROR|Graphics quality"
status=${PIPESTATUS[0]}
if ((status != 0)); then
	echo "ERROR: tools/screenshot.sh failed ($status)" >&2
	exit "$status"
fi
echo "--- seam (strip $((32)) px, pass = diff <= 10 % or <= natural + 6 %) ---"
for i in "${!files[@]}"; do
	printf '%s: ' "${list[$i]}"
	measure "${files[$i]}" | sed 's/^[^:]*: //'
done | tee "$out/result.txt"
! grep -q "FAIL\|^[a-z_0-9]*: $" "$out/result.txt"
