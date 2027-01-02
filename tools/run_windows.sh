#!/usr/bin/env bash
# Runs the game with the Windows build of Godot (from WSL), so it renders on the GPU –
# under WSLg with an old Mesa the Linux build falls back to software rendering (llvmpipe).
# Usage: tools/run_windows.sh [--editor] [--import] [--local] [--quality=low|performance|high] [--aa=<mode>] [--dynres] [--scenario=<name>] [--scene=<name>] [--side=<id>] [--debug] [--terrain-viewer]
#   --quality  force the graphics quality (default: auto-detected, HIGH on the GPU); passed as a user argument
#   --aa       HIGH antialiasing / upscaling candidate (TASK-231): msaa4, taa, fsr2_quality (default),
#              fsr2_balanced, msaa2_fxaa; --dynres the optional dynamic resolution; user arguments
#   --scenario start the battle with that scenario (suwalki_battle); a user argument
#   --scene   open a scene directly: staff_map, battle, menu, arena (as in run.sh)
#   --side    the side the staff map is viewed as: nato (default) or russia; a user argument
#   --terrain-viewer  with --scene=staff_map: the bare map; click a hex to view its terrain, no units / HUD; a user argument
#   --debug   debug mode: the F9 panel on the staff map; a user argument
#   --editor  open the editor instead of the game
#   --import  refresh the class cache with the Linux Godot first (done by itself, ~20 s, when the
#             class_name list of src/ differs from the cache, e.g. after a merge)
#   (default) the game runs from a mirror of the project on the Windows disk
#             (%LOCALAPPDATA%\eastern-flank-run, tools/windows_godot.sh sync_windows_mirror): Windows
#             reads \\wsl.localhost file by file over the 9P bridge, which made the battle scene's
#             load (scripts, resources) take ~18-30 s instead of a few. The mirror is brought up to
#             date before every start (only changed files, well under a second; the first sync copies
#             the whole project, ~2 min). If it cannot be synced the game starts from the WSL path
#             with a warning. Saves and settings are in user:// either way.
#   --wsl-path  run from the WSL path anyway (WINDOWS_MIRROR=0 does the same for every tool)
#   --local   kept for old commands: the mirror is the default now
#   The editor (--editor) always opens the repository itself, so edits land in it.
# The Windows Godot path can be set with GODOT_WIN (WSL path, e.g. /mnt/c/Godot/Godot_v4.5.1-stable_win64.exe);
# otherwise the usual places on C: are searched (tools/windows_godot.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tools/windows_godot.sh
source tools/windows_godot.sh

GODOT_WIN="$(find_windows_godot || true)"
# With systemd on, WSL sometimes loses the binfmt entry that runs .exe files: every Windows call
# then fails with "exec format error" and the script used to stop without a word.
if ! (cd /mnt/c && cmd.exe /c ver) >/dev/null 2>&1; then
	echo "WSL cannot start Windows programs (cmd.exe: exec format error). Re-register the interop:" >&2
	echo "  sudo sh -c 'echo :WSLInterop:M::MZ::/init:PF > /proc/sys/fs/binfmt_misc/register'" >&2
	echo "or, for good, put ':WSLInterop:M::MZ::/init:PF' into /usr/lib/binfmt.d/WSLInterop.conf and run 'wsl --shutdown' from Windows." >&2
	exit 1
fi
if [[ -z "$GODOT_WIN" ]]; then
	windows_godot_missing_help
	exit 127
fi

# Scripts whose class_name is missing from Godot's class cache fail to compile ("not declared in the
# current scope": a grey screen instead of the battle).
class_cache_is_current() {
	local cache=.godot/global_script_class_cache.cfg
	[[ -f "$cache" ]] || return 1
	diff -q \
		<(grep -roP --include='*.gd' '^class_name \K\w+' src tests tools | sort) \
		<(awk -F'"' '/^"class":/ { name = $4 } /^"path":/ { sub("res://", "", $4); print $4 ":" name }' "$cache" | sort) \
		>/dev/null
}

import_project() {
	local linux_godot
	linux_godot="$(command -v "${GODOT:-godot}" || echo "$HOME/.local/bin/godot")"
	"$linux_godot" --headless --path . --import >/dev/null 2>&1 || true
}

editor=()
wsl_path=0
import=0
user_args=()
scene_path=()
for arg in "$@"; do
	case "$arg" in
	--editor) editor=(--editor) ;;
	--local) ;;
	--wsl-path) wsl_path=1 ;;
	--quality=* | --aa=* | --dynres | --scenario=* | --side=* | --debug | --terrain-viewer) user_args+=("$arg") ;;
	--scene=*)
		case "${arg#--scene=}" in
		staff_map) scene_path=(res://scenes/operational/staff_map.tscn) ;;
		battle) scene_path=(res://scenes/battle/battle.tscn) ;;
		menu) scene_path=(res://scenes/ui/main_menu.tscn) ;;
		arena) scene_path=(res://scenes/battle/arena.tscn) ;;
		*) echo "Unknown --scene '${arg#--scene=}' (staff_map, battle, menu, arena)" >&2; exit 2 ;;
		esac
		;;
	--import) import=1 ;;
	*)
		echo "Unknown argument: $arg. Usage: tools/run_windows.sh [--editor] [--import] [--wsl-path] [--quality=low|performance|high] [--aa=<mode>] [--dynres] [--scenario=<name>] [--scene=<name>] [--side=<id>] [--debug] [--terrain-viewer]" >&2
		exit 2
		;;
	esac
done

if [[ $import -eq 1 ]] || ! class_cache_is_current; then
	echo "Refreshing Godot's class cache (~20 s) ..."
	import_project
fi

# The game runs from a Windows-local mirror of the project (see the header); the editor never does.
project_dir="$PWD"
if [[ ${#editor[@]} -eq 0 && $wsl_path -eq 0 ]]; then
	mirror="$(windows_mirror_dir eastern-flank-run)" || mirror=""
	if [[ -n "$mirror" ]] && sync_windows_mirror "$PWD" "$mirror"; then
		project_dir="$mirror"
	elif [[ "${WINDOWS_MIRROR:-}" != "0" ]]; then
		echo "WARNING: the Windows mirror could not be synced, running from \\\\wsl.localhost (slow load)" >&2
	fi
fi

# The window opens in the stored mode at once (GameWindow): switching after the load shows the splash
# in a window and moves the window while the menu appears.
window_args=()
if [[ ${#editor[@]} -eq 0 ]]; then
	app_data="$(cd /mnt/c && cmd.exe /c 'echo %APPDATA%' 2>/dev/null | tr -d '\r')"
	if ! tr -d '\r' 2>/dev/null <"$(wslpath -u "$app_data")/Godot/app_userdata/Eastern Flank/settings.cfg" |
		grep -qx 'full_screen=false'; then
		window_args=(--fullscreen)
	fi
	# --fullscreen still opens a window for half a second; the project setting does not. Only the
	# game runs from this mirror, so its override.cfg changes no tool.
	if [[ "$project_dir" != "$PWD" ]]; then
		printf '[display]\n\nwindow/size/mode=%d\n' "$((${#window_args[@]} > 0 ? 3 : 0))" >"$project_dir/override.cfg"
		window_args=()
	fi
fi

# Started through PowerShell's Start-Process, so Godot doesn't depend on this WSL session:
# a process backgrounded here is killed when the session ends (e.g. `wsl tools/run_windows.sh`
# from Windows), and `cmd.exe /c start` blocks until Godot exits. The working directory is
# C: because Windows programs can't start in a WSL (UNC) directory.
args="'--path','$(wslpath -w "$project_dir")'"
for arg in "${editor[@]}" "${window_args[@]}" "${scene_path[@]}"; do
	args+=",'$arg'"
done
if [[ ${#user_args[@]} -gt 0 ]]; then
	args+=",'--'"
	for arg in "${user_args[@]}"; do
		args+=",'$arg'"
	done
fi
pid="$(cd /mnt/c && powershell.exe -NoProfile -NonInteractive -Command \
	"(Start-Process -FilePath '$(wslpath -w "$GODOT_WIN")' -ArgumentList $args -PassThru).Id" \
	</dev/null | tr -d '\r')"
echo "Started $(basename "$GODOT_WIN")${editor[*]:+ ${editor[*]}} (PID $pid)"
