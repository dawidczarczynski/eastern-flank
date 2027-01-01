#!/usr/bin/env bash
# Renders the battle scene in a window, saves a PNG of the viewport and quits – lets agents "see" the game.
# Usage: tools/screenshot.sh [out.png] [--frames=N] [--windows | --linux] [--quality=low|performance|high]
#   --quality force the graphics quality (default: auto-detected: HIGH with --windows, LOW with --linux); the run prints a "Graphics quality:" line
#   out.png   default .screenshots/battle.png (project root); a relative path is resolved against the current directory.
#             Keep custom paths under .screenshots/ or outside the project – elsewhere Godot would import the PNG.
#   --frames  rendered frames to wait before capturing (1-600, default 10)
#   --windows render with the Windows Godot console build (GPU, D3D12, Forward+ with SSAO) – the
#             default under WSL when it is found (tools/windows_godot.sh; GODOT_WIN overrides the path)
#   --linux   render with the Linux Godot (under WSLg: software OpenGL, Compatibility look, no SSAO)
#   SCREENSHOT_SCENE=menu|catalog|staff_map renders the main menu / unit catalog / operational staff map instead of the battle (staff map options: SCREENSHOT_STAFF_MAP, header of tools/screenshot.gd) (see the header of tools/screenshot.gd)
#   SCREENSHOT_BORDER=1 writes <shot>.border.json (the map border projected with the camera, TASK-228; tools/border_seam.sh)
#   SCREENSHOT_RESOLUTION=<W>x<H> window and PNG size (default 1280x720)
#   SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=<col>:<row> renders the devtools terrain viewer at that operational hex (no units, no HUD)
#   SCREENSHOT_MENU_PAGE=<continue|campaign|skirmish|units|settings|devtools> (with SCREENSHOT_SCENE=menu) opens that page of the main menu; SCREENSHOT_HUD_SIZE=<100|125|150> draws the HUD v4 parts larger; SCREENSHOT_SAVES=<folder, a path of the Godot build that renders> reads the campaign saves there
#   SCREENSHOT_SCENE=menu SCREENSHOT_SHOTS=brigade:<empty|filled|drag|replace|out|over|russia|open|delete|ask|taken|broken|fight>[;<HUD size>],... renders states of the brigade builder (TASK-345c, tools/screenshot_brigade.gd); page:brigades is its menu page
#   SCREENSHOT_SCENARIO=suwalki_battle starts that scenario (Scenario.NAMES) instead of the default one (BattleOptions.DEFAULT_SCENARIO)
#   SCREENSHOT_SKIRMISH=<mission>[:<place>[:<side>[:<limit>[:<own ready id>[:<enemy ready id>]]]]] (TASK-345d) sets the Skirmish page (SCREENSHOT_SCENE=menu, page:skirmish) or starts that skirmish as the page does (battle scene); empty parts keep the defaults
#   SCREENSHOT_PLAYER=1 leads the other side in the battle; SCREENSHOT_VEHICLES=1 (with SCREENSHOT_SCENARIO=contact_battle) starts it with about 60 single vehicles (TASK-346d)
#   SCREENSHOT_SHOTS=staff:<token>+<token>...,staff:... saves several of its states in one run (<out>_staff_<n>.png); SCREENSHOT_PAN=map with SCREENSHOT_MEASURE_FRAMES times panning and zooming it
#   SCREENSHOT_CONTACT=<col>:<row>:<col>:<row> starts the contact battle of that attacker / defender hex pair (TASK-094b debug preview) instead of a scenario
#   EF_AA=msaa4|taa|fsr2_quality|fsr2_balanced|msaa2_fxaa picks the HIGH antialiasing / upscaling candidate (TASK-231; also tools/perf.sh --suite); EF_DYNRES=1 the optional dynamic resolution
#   EF_LOOK_STUDY=<name>[+<name>...] renders a look of the graphics study (TASK-317a, tools/look_study.gd; also tools/perf.sh --suite); SCREENSHOT_CLEAN=hud,panels,decor,units,markers leaves those layers out of the picture
#   EF_MOOD=storm|haze|clear|rain|dusk picks the light and weather of the battle look (TASK-317b, data/visuals/moods/; default: the battle's own mood, TASK-324)
#   SCREENSHOT_MIN_DISTANCE=<0.05-7> lets SCREENSHOT_CAMERA / SCREENSHOT_FOCUS zoom closer than the game allows (below 0.18)
#   SCREENSHOT_NEAR=1 (TASK-317d) at: / view: shots switch the near terrain and the full buildings (LOD0) on by the camera's distance, as play does; off (default), a battle that starts far out shows its coarser LODs up close. The frame suite always has them on (TASK-328); SCREENSHOT_NEAR=0 with tools/perf.sh --suite measures without them
#   LOAD_FULL=1 (default; TASK-275m) the loading screen builds every chunk layer's whole ring and waits for the terrain macro bakes, so shots and timings are deterministic; LOAD_FULL=0 loads as the game does (only the start view, the rest streams in after the first frame; tools/load_time.sh)
#   SCREENSHOT_COLD=1 (tools/perf.sh --suite --cold, TASK-239) runs with the Godot pipeline cache off and a throw-away user dir (Windows build; the run uses its own copy of the mirror with an override.cfg, removed afterwards)
# Exit codes: 0 saved, 1 blank image / script error / failure, 2 no display or invalid arguments,
#             124 timeout (60 s for the render, not counting the import / mirror sync before it;
#             SCREENSHOT_TIME_LIMIT=<seconds> raises it, e.g. 180 for the Suwalki battle with
#             SCREENSHOT_MEASURE_FRAMES), 127 Godot not found.
# Speed (~20 s for a battle under WSL, was ~75 s): `godot --import` (~12 s) runs only when a
#   class_name or an asset changed since the last one (SCREENSHOT_IMPORT=1 forces it), and the Windows
#   Godot runs on a Windows-local mirror of the project (%LOCALAPPDATA%\eastern-flank-mirror, synced
#   incrementally in well under a second; the first sync copies everything, ~1-2 min; WINDOWS_MIRROR=0
#   reads the project over \\wsl.localhost instead, ~40 s slower) – see tools/windows_godot.sh. The
#   last stdout lines are "Screenshot saved: <path>" and "Timing: engine + scripts X s, scene built Y s,
#   saved Z s; video memory M MB"; stderr ends with "Screenshot run: N s". Several shots of one scene: SCREENSHOT_SHOTS
#   (one run). A crash of Godot's teardown after the PNG was saved is ignored (exit 0).
# Parallel sessions queue: one render tool at a time (acquire_render_lock, RENDER_QUEUE_TIMEOUT).
# The Linux Godot path can be overridden with GODOT; GODOT_RENDERING_DRIVER (e.g. opengl3) is passed as --rendering-driver.
set -uo pipefail
SECONDS=0
export LOAD_FULL="${LOAD_FULL:-1}"
TIME_LIMIT="${SCREENSHOT_TIME_LIMIT:-60}"
if ! [[ "$TIME_LIMIT" =~ ^[0-9]+$ ]] || ((TIME_LIMIT < 1)); then
	echo "ERROR: SCREENSHOT_TIME_LIMIT must be a positive number of seconds" >&2
	exit 2
fi
caller_dir="$PWD"
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"

# shellcheck source=tools/windows_godot.sh
source tools/windows_godot.sh

# --windows / --linux pick the Godot build; positional arguments are output paths: make them
# absolute (relative to the caller). Options and validation are handled by tools/screenshot_options.gd.
platform=""
args=()
has_output=0
for arg in "$@"; do
	case "$arg" in
	--windows) platform="windows" ;;
	--linux) platform="linux" ;;
	-*) args+=("$arg") ;;
	/*)
		has_output=1
		args+=("$arg")
		;;
	*)
		has_output=1
		args+=("$caller_dir/$arg")
		;;
	esac
done
if [[ $has_output -eq 0 ]]; then
	args+=("$project_dir/.screenshots/battle.png")
fi

godot_win="$(pick_windows_godot "$platform")" || exit 127
if [[ -z "$godot_win" && -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
	echo "ERROR: no graphical environment (neither DISPLAY nor WAYLAND_DISPLAY is set) – screenshots need a window." >&2
	exit 2
fi

# SCREENSHOT_RESOLUTION=1920x1080 renders and validates another size (the main menu backdrops).
resolution="${SCREENSHOT_RESOLUTION:-1280x720}"
export SCREENSHOT_RESOLUTION="$resolution"
GODOT="${GODOT:-godot}"
# tools/install_godot.sh installs to ~/.local/bin, which zsh does not have on PATH by default.
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi

# .gdignore keeps Godot from importing the PNGs (no *.import files).
mkdir -p .screenshots
touch .screenshots/.gdignore

# Parallel sessions: wait for any other render tool to finish first (tools/windows_godot.sh).
acquire_render_lock "$project_dir" || exit $?

# Importing refreshes the class cache (class_name) – without it new classes are not visible in --script
# mode – and imports new / changed assets. It costs ~12 s even when nothing changed, so it runs only
# when a class_name or an asset changed since the last one (import_needed, tools/windows_godot.sh).
if [[ "${SCREENSHOT_IMPORT:-}" == "1" ]] || import_needed "$project_dir"; then
	timeout "$TIME_LIMIT" "$GODOT" --headless --path . --import >/dev/null 2>&1
	import_status=$?
	if [[ $import_status -eq 124 ]]; then
		echo "ERROR: import timed out" >&2
		exit 124
	fi
	[[ $import_status -eq 0 ]] && mark_imported "$project_dir"
fi

# The limit is for the render itself (the import above has its own).
remaining="$TIME_LIMIT"
errors="$(mktemp)"
output="$(mktemp)"
trap 'rm -f "$errors" "$output"; cold_end' EXIT
trap 'exit 130' INT TERM

# SCREENSHOT_COLD=1: every pipeline compiles afresh. The run happens in its OWN copy of the Windows
# mirror (<mirror>-cold, rsynced from the shared one), where an override.cfg turns the pipeline cache
# off and moves user:// to a throw-away directory – the shared mirror and the repo never get an
# override.cfg, so no other run can pick it up. Both are removed at exit (the copy keeps no cfg).
# The GPU driver's own shader cache stays (it cannot be cleared portably). Windows build only.
cold_cfg=""
cold_user=""
cold_fail() {
	echo "ERROR: SCREENSHOT_COLD: $1" >&2
	exit 2
}
# cold_begin <cold run dir>: writes the override.cfg there and names the throw-away user dir.
cold_begin() {
	local name="eastern-flank-cold-$$" appdata
	appdata="$(cd /mnt/c && cmd.exe /c 'echo %APPDATA%' 2>/dev/null | tr -d '\r')"
	if [[ -z "$appdata" || "$appdata" == *%* ]]; then
		cold_fail "cannot resolve %APPDATA% for the throw-away user dir"
	fi
	appdata="$(wslpath -u "$appdata")"
	# Leftovers of killed cold runs (older than a day).
	find "$appdata" -maxdepth 1 -name 'eastern-flank-cold-*' -mmin +1440 -exec rm -rf {} + 2>/dev/null
	cold_user="$appdata/$name"
	cold_cfg="$1/override.cfg"
	printf '[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="%s"\n[rendering]\nrendering_device/pipeline_cache/enable=false\n' \
		"$name" >"$cold_cfg" || cold_fail "cannot write $cold_cfg"
	[[ -s "$cold_cfg" ]] || cold_fail "$cold_cfg is empty"
}
cold_end() {
	[[ -n "$cold_cfg" ]] && rm -f "$cold_cfg"
	[[ -n "$cold_user" ]] && rm -rf "$cold_user"
	return 0
}

# Godot prints its own log lines before the result, so the last stdout line is the script's result.
# stderr is collected so that script errors in the scene fail the run (like tools/test.sh).
if [[ -n "$godot_win" ]]; then
	win_args=()
	for arg in "${args[@]}"; do
		if [[ "$arg" == /* ]]; then
			win_args+=("$(wslpath -w "$arg")")
		else
			win_args+=("$arg")
		fi
	done
	GODOT_WIN_ENV="SCREENSHOT_SKIRMISH SCREENSHOT_SKIRMISH_SAVED SCREENSHOT_SELECT_UNIT SCREENSHOT_PUT SCREENSHOT_HOVER_UNIT SCREENSHOT_CAMERA SCREENSHOT_PITCH_OFFSET SCREENSHOT_MIN_DISTANCE SCREENSHOT_LOOK SCREENSHOT_MARKS SCREENSHOT_WRECK SCREENSHOT_PLATOON SCREENSHOT_HURT SCREENSHOT_FOCUS SCREENSHOT_MEASURE_FRAMES SCREENSHOT_PROFILE SCREENSHOT_SUITE SCREENSHOT_STRESS SCREENSHOT_STRESS_WRECKS SCREENSHOT_STRESS_CRATERS SCREENSHOT_STRESS_BURNS SCREENSHOT_STRESS_CENTER DAMAGE_VERIFY SCREENSHOT_NOTICE SCREENSHOT_SHOTS SCREENSHOT_PLAYER SCREENSHOT_VEHICLES SCREENSHOT_SCENE SCREENSHOT_SHEET_CLOSE SCREENSHOT_LOCALE SCREENSHOT_CATALOG SCREENSHOT_SALVO SCREENSHOT_ARENA SCREENSHOT_FOV SCREENSHOT_MOVE SCREENSHOT_SCENARIO SCREENSHOT_STAFF_MAP SCREENSHOT_CONTACT SCREENSHOT_TERRAIN SCREENSHOT_MENU_PAGE SCREENSHOT_HUD_SIZE SCREENSHOT_SAVES SCREENSHOT_HUD_RIBBON SCREENSHOT_RESOLUTION SCREENSHOT_COLD FOREST_FULL_VERIFY SHRUB_VERIFY GRASS_VERIFY CROP_VERIFY CROP_FAR_VERIFY FAR_SHADOW_VERIFY FAR_SHADOW_NEAR_M SCREENSHOT_PAN SCREENSHOT_FREEZE_CLOUDS SCREENSHOT_HIDE SCREENSHOT_PICK SCREENSHOT_BORDER TERRAIN_MACRO_VERIFY TERRAIN_MACRO_BAND_M TERRAIN_MACRO_OFF TERRAIN_MACRO_REBAKE SHADOW_CASTER_RULES_OFF SHADOW_CASTER_DEBUG EF_AA EF_DYNRES LOAD_TIMELINE_BLOCK SCREENSHOT_ROAD_RING LOAD_FULL SCREENSHOT_STREAM SCREENSHOT_LOADING_STAGE LOAD_LOG MASK_GPU_VERIFY MASK_GPU_OFF RING_WATER_OFF TOWN_GREEN_OFF TOWN_PLACES_VERIFY TOWN_FURNITURE_OFF TOWN_FENCES_OFF TOWN_VILLAGE_FENCES EF_LOOK_STUDY EF_MOOD SCREENSHOT_CLEAN SCREENSHOT_FREEZE_WIND SCREENSHOT_NEAR SCENE_CARS_OFF" \
	# A Windows-local copy of the project: reading it through \\wsl.localhost costs ~40 s per run.
	run_dir="$project_dir"
	mirror="$(windows_mirror_dir)" || mirror=""
	if [[ -n "$mirror" ]] && sync_windows_mirror "$project_dir" "$mirror"; then
		run_dir="$mirror"
	elif [[ "${WINDOWS_MIRROR:-}" != "0" ]]; then
		echo "WARNING: the Windows mirror could not be synced, reading the project over \\\\wsl.localhost (slow)" >&2
	fi
	if [[ "${SCREENSHOT_COLD:-}" == "1" ]]; then
		[[ "$run_dir" == "$mirror" && -n "$mirror" ]] || cold_fail "needs the Windows mirror (not WINDOWS_MIRROR=0)"
		cold_dir="${mirror}-cold"
		mkdir -p "$cold_dir" || cold_fail "cannot create $cold_dir"
		rsync -a --delete --exclude override.cfg "$mirror/" "$cold_dir/" || cold_fail "cannot copy the mirror"
		run_dir="$cold_dir"
		cold_begin "$run_dir"
	else
		rm -f "$run_dir/override.cfg" # a stale one must never reach a normal run
	fi
	run_windows_godot "$godot_win" "$remaining" "$output" "$errors" "$run_dir" \
		--resolution "$resolution" --script res://tools/screenshot.gd -- "${win_args[@]}"
	status=$?
	print_with_wsl_paths "$output" "Screenshot saved: "
else
	driver=()
	if [[ -n "${GODOT_RENDERING_DRIVER:-}" ]]; then
		driver=(--rendering-driver "$GODOT_RENDERING_DRIVER")
	fi
	[[ "${SCREENSHOT_COLD:-}" == "1" ]] && cold_fail "needs the Windows build"
	rm -f "$project_dir/override.cfg" # a stale one must never reach a normal run
	timeout "$remaining" "$GODOT" --path . --resolution "$resolution" "${driver[@]}" \
		--script res://tools/screenshot.gd -- "${args[@]}" 2>"$errors"
	status=$?
fi
# The engine's teardown noise (leaked RIDs / instances at exit) hides real errors: leave it out.
grep -vE "leaked|Leaked|still in use at exit|were never freed|Pages in use exist at exit|PSO caching is not implemented|^   at: (~|_free_rids|finalize|cleanup|clear|pipeline_cache_create)" \
	"$errors" >&2
if [[ $status -eq 0 ]] && grep -qE "SCRIPT ERROR|Parse Error|Failed to load script" "$errors"; then
	echo "ERROR: the log contains script errors (see above)." >&2
	exit 1
fi
# Godot 4.5 on D3D12 may crash in its teardown after quit(0) (exit 5 = 0xC0000005). A run that saved
# its PNGs and only failed that way counts as done; 1 / 2 are the script's own failures.
if [[ $status -ne 0 && $status -ne 1 && $status -ne 2 && $status -ne 124 && $status -ne 127 ]] &&
	[[ -n "$godot_win" ]] && grep -q "^Screenshot saved: " "$output" &&
	! grep -qE "SCRIPT ERROR|Parse Error|Failed to load script|^ERROR: (invalid|unknown|blank|could not)" "$errors"; then
	echo "(Godot exited with $status during shutdown, after the screenshot was saved – ignored)" >&2
	status=0
fi
echo "Screenshot run: ${SECONDS} s" >&2
exit $status
