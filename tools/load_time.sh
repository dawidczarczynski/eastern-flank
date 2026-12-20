#!/usr/bin/env bash
# Times the terrain viewer's load (TASK-275a) on the reference hexes: each run opens the devtools
# terrain viewer headlessly-scripted (tools/screenshot.sh, SCREENSHOT_SCENE=terrain_view) with the
# Windows Godot (GPU) under WSL, and the game's own load timeline (LoadTimeline, printed when the
# loading screen is released = "scene built") is collected.
#
# Usage: tools/load_time.sh [--runs=N] [--hexes=47:45,town,64:17] [--out=DIR]
#   --runs   runs per hex (default 3; the median run's timeline is printed in full)
#   --hexes  comma-separated SCREENSHOT_TERRAIN values: <col>:<row> operational hexes of the
#            Suwalki theatre, or `town` (the contact battle cut at Suwalki town, the frame suite's
#            suwalki_town group). Default: the three reference hexes of TASK-275.
#   --out    directory for the logs and screenshots (default .screenshots/load_time)
# Prints per hex: every run's "scene built" seconds (and, TASK-275b, when the road ribbon layer's
# view ring was complete after the load: SCREENSHOT_ROAD_RING; TASK-275m: the deferred stages after
# "scene built", its "Load deferred:" line), the median and the median run's per-stage table
# (LOAD_TIMELINE_BLOCK=1). Loads as the game does (LOAD_FULL=0: only the start view behind the
# loading screen). Exit 1 when a run failed (no timeline line). SCREENSHOT_ROAD_RING=<ms> raises the
# road ring wait's cap (default 180 s; TASK-275i measured Vilnius with 600000).
# The terrain viewer's live load log (TASK-276) is off in these runs (LOAD_LOG=0); LOAD_LOG=1
# tools/load_time.sh measures with it on.
set -uo pipefail
cd "$(dirname "$0")/.."

runs=3
hexes="47:45,town,64:17"
out=".screenshots/load_time"
for arg in "$@"; do
	case "$arg" in
		--runs=*) runs="${arg#--runs=}" ;;
		--hexes=*) hexes="${arg#--hexes=}" ;;
		--out=*) out="${arg#--out=}" ;;
		-h | --help)
			sed -n '2,15p' "$0"
			exit 0
			;;
		*)
			echo "ERROR: unknown argument '$arg'" >&2
			exit 2
			;;
	esac
done
mkdir -p "$out"
out="$(realpath "$out")"
status=0
IFS=',' read -ra hex_list <<<"$hexes"
for hex in "${hex_list[@]}"; do
	tag="${hex//:/_}"
	declare -a totals=()
	for ((run = 1; run <= runs; run++)); do
		log="$out/${tag}_run${run}.log"
		LOAD_LOG="${LOAD_LOG:-0}" LOAD_FULL=0 SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN="$hex" LOAD_TIMELINE_BLOCK=1 SCREENSHOT_ROAD_RING="${SCREENSHOT_ROAD_RING:-1}" \
			SCREENSHOT_FREEZE_CLOUDS=1 SCREENSHOT_TIME_LIMIT="${SCREENSHOT_TIME_LIMIT:-1500}" \
			tools/screenshot.sh "$out/${tag}_run${run}.png" >"$log" 2>&1
		line="$(grep -m1 '^Load timeline:' "$log")"
		if [[ -z "$line" ]]; then
			echo "$hex run $run: FAILED (no load timeline; see $log)" >&2
			status=1
			continue
		fi
		seconds="$(sed -E 's/.*; scene built ([0-9.]+) s;.*/\1/' <<<"$line")"
		totals+=("$seconds $run")
		echo "$hex run $run: scene built $seconds s  ($(grep -m1 '^Timing:' "$log"))"
		ring="$(grep "^Road ribbons: \(start radius\|view ring\)" "$log" | sed -E "s/;.*//" | paste -sd ";" -)"
		[[ -n "$ring" ]] && echo "  $ring"
		rings="$(grep -m1 '^Chunk rings:' "$log" | sed -E 's/^Chunk rings: //')"
		[[ -n "$rings" ]] && echo "  $rings"
		deferred="$(grep -m1 '^Load deferred:' "$log" | sed -E 's/^[^;]*; //')"
		[[ -n "$deferred" ]] && echo "  deferred: $deferred"
	done
	if ((${#totals[@]} == 0)); then
		continue
	fi
	median="$(printf '%s\n' "${totals[@]}" | sort -n | sed -n "$(((${#totals[@]} + 1) / 2))p")"
	echo "== $hex: median scene built ${median% *} s (run ${median#* } of ${#totals[@]})"
	log="$out/${tag}_run${median#* }.log"
	grep -m1 '^Load timeline:' "$log"
	awk '/^Load timeline:/{on=1; next} on && /^  /{print; next} on{exit}' "$log"
	unset totals
done
exit $status
