#!/usr/bin/env bash
# Frame cost of the battle scene on the GPU: frame time, draw calls, triangles and a breakdown of
# what each part of the picture costs (grass, trees, shadows, SSAO, MSAA, ...; tools/perf_profile.gd).
# Run it before and after adding a visual detail; the budget is 16.6 ms (60 FPS) on the target GPU.
# Usage: tools/perf.sh [--no-breakdown | --only=trees,shadows] [--resolution=1920x1080] [--scenario=<name>]
#        tools/perf.sh --suite [--record] [--compare] [--cold] [--resolution=1920x1080] [--windows|--linux]
#   --only  run only the breakdown rows whose name contains one of these words
#   --suite the frame suite (TASK-230, ADR 0036): the fixed views of tools/perf_views.json (on
#           Suwalki: overview, mid, shore, in_forest, crop_field, village, first_fight and the crowded
#           "stress" view), one Godot process per group, one table row per view. --record appends
#           the rows to docs/perf/history.csv (commit it); --compare prints the change against the
#           last recorded row of each view and exits 3 if one got > 0.5 ms avg or > 10 % more draws
#           worse, one more pipeline compile, or a worst frame (hitch ms) > 10 ms and > 20 % worse
#           (TASK-239; per view: hitch ms, hitches over 25 ms and compiles, all incl. the settle frames).
#           TASK-240b: in a warm run any view with a blocking (DRAW) compile fails --compare; other
#           kinds (SPECIALIZATION, SURFACE, ...) are only reported; --cold runs are not gated on it.
#           Absolute budget (TASK-248): every --suite run (with or without --compare) exits 3 when a
#           view's avg is over `budget_ms` of tools/perf_views.json (16.6 ms; a view may override
#           it) and names the view, its avg and the budget – on the device / quality the history
#           was recorded with; on another device the same lines are only a warning.
#           Each quality level is measured apart (ADR 0056): without an option HIGH, with
#           --quality=performance PERFORMANCE; their limits (HIGH 22.2 ms, with a target of 16.6 ms
#           that is only reported; PERFORMANCE 16.6 ms) are the `qualities` entry of
#           tools/perf_views.json. Rows are only compared with rows of the same level.
#   --cold  (with --suite) every pipeline compiles afresh: the Godot pipeline cache is off and user://
#           is a throw-away directory (SCREENSHOT_COLD=1, see tools/screenshot.sh); history mode `cold`,
#           never compared with warm rows. The GPU driver's own shader cache stays (not clearable).
#   Camera: SCREENSHOT_CAMERA / SCREENSHOT_FOCUS as for tools/screenshot.sh (default: the overview).
#   Other tools/screenshot.sh options and variables pass through (--quality=low, --linux, ...).
set -uo pipefail
cd "$(dirname "$0")/.."
resolution="${SCREENSHOT_RESOLUTION:-1920x1080}"
profile=1
suite=""
record=()
mode=warm
args=()
for arg in "$@"; do
	case "$arg" in
	--no-breakdown) profile="" ;;
	--only=*) profile="${arg#--only=}" ;;
	--resolution=*) resolution="${arg#--resolution=}" ;;
	--scenario=*) export SCREENSHOT_SCENARIO="${arg#--scenario=}" ;;
	--suite) suite=1 ;;
	--cold) mode=cold ;;
	--record | --compare) record+=("$arg") ;;
	*) args+=("$arg") ;;
	esac
done
log="$(mktemp)"
logs=()
trap 'rm -f "$log" "${logs[@]}"' EXIT
if [[ "${SCREENSHOT_NEAR:-}" == 0 && ${#record[@]} -gt 0 ]]; then
	echo "ERROR: --record and --compare do not work with SCREENSHOT_NEAR=0: the recorded rows are measured with the near layers on" >&2
	exit 2
fi
if [[ "$mode" == cold && -z "$suite" ]]; then
	echo "ERROR: --cold belongs to --suite" >&2
	exit 2
fi
if [[ -n "$suite" ]]; then
	if [[ -n "${SCREENSHOT_SCENARIO:-}" || -n "${SCREENSHOT_FOCUS:-}" || -n "${SCREENSHOT_CAMERA:-}" ]]; then
		echo "ERROR: --suite takes its maps and cameras from tools/perf_views.json (no --scenario, SCREENSHOT_FOCUS or SCREENSHOT_CAMERA)" >&2
		exit 2
	fi
	# One mood for every group: the recorded rows are storm (TASK-324: battles name their own).
	export EF_MOOD="${EF_MOOD:-storm}"
	if [[ "$EF_MOOD" != storm && ${#record[@]} -gt 0 ]]; then
		echo "ERROR: --record and --compare do not work with EF_MOOD=$EF_MOOD: the recorded rows are measured in storm" >&2
		exit 2
	fi
	# One process per group (the map is fixed when the battle is built).
	mapfile -t groups < <(python3 tools/perf_history.py groups)
	for line in "${groups[@]}"; do
		IFS="|" read -r group scenario terrain <<<"$line"
		# A group with a `terrain` hex is the terrain viewer's map of it (TASK-350), not a scenario.
		group_log="$(mktemp)"
		logs+=("$group_log")
		echo "Suite group $group ..." >&2
		SCREENSHOT_SUITE="$group" SCREENSHOT_SCENARIO="$scenario" \
			SCREENSHOT_SCENE="${terrain:+terrain_view}" SCREENSHOT_TERRAIN="$terrain" \
			SCREENSHOT_COLD="$([[ "$mode" == cold ]] && echo 1)" \
			SCREENSHOT_RESOLUTION="$resolution" SCREENSHOT_MEASURE_FRAMES="" SCREENSHOT_PROFILE="" \
			SCREENSHOT_TIME_LIMIT="${SCREENSHOT_TIME_LIMIT:-900}" \
			tools/screenshot.sh .screenshots/perf.png --frames=60 "${args[@]}" >"$group_log" 2>&1 </dev/null
		if ! grep -q "^SUITE_ROW" "$group_log"; then
			echo "ERROR: the suite group '$group' printed no rows:" >&2
			tail -30 "$group_log" >&2
			exit 1
		fi
	done
	python3 tools/perf_history.py report "${logs[@]}" --mode="$mode" "${record[@]}"
	exit $?
fi
SCREENSHOT_RESOLUTION="$resolution" SCREENSHOT_PROFILE="$profile" \
	SCREENSHOT_MEASURE_FRAMES="${SCREENSHOT_MEASURE_FRAMES:-200}" \
	SCREENSHOT_TIME_LIMIT="${SCREENSHOT_TIME_LIMIT:-600}" \
	tools/screenshot.sh .screenshots/perf.png --frames=120 "${args[@]}" >"$log" 2>&1
status=$?
# The window may be smaller than asked for (desktop size), which fails only the PNG size check.
if ! grep -E "Using Device|Graphics quality|Frame time|Render:|^  (baseline|without) |Frame cost|SCRIPT ERROR|screenshot is|NOTE: the window" "$log"; then
	cat "$log"
	exit "$status"
fi
grep -q "Frame time" "$log"
