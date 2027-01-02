#!/usr/bin/env bash
# Runs the game (needs a graphical environment – in WSL2 it works through WSLg).
# Usage: tools/run.sh [--editor] [--quality=low|performance|high] [--scenario=<name>] [--scene=<name>] [--side=<id>] [--debug] [--terrain-viewer]
#   --quality  force the graphics quality (default: auto-detected; LOW on software rendering)
#   --scenario start the battle with that scenario (suwalki_battle)
#   --scene    open a scene directly instead of the main menu: staff_map (the operational staff map, TASK-093a), battle, menu, arena (dev bench: place units of both sides and command them freely)
#   --debug    debug mode: the F9 panel on the staff map (user argument)
#   --terrain-viewer  with --scene=staff_map: the bare map; click a hex to view its terrain as the battle draws it, no units / HUD (devtools "Terrain viewer")
#   --side     the side the staff map is viewed as: nato (default) or russia (TASK-092b)
# The Godot path can be overridden with the GODOT variable.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"

# tools/install_godot.sh installs to ~/.local/bin, which zsh does not have on PATH by default.
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "Could not find '$GODOT'. Install it: tools/install_godot.sh or set GODOT=/path/to/godot" >&2
	exit 127
fi

# Importing refreshes the class cache (class_name) – without it a fresh clone fails with "not declared in the current scope" errors.
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

user_args=()
editor=0
scene=""
for arg in "$@"; do
	case "$arg" in
	--editor) editor=1 ;;
	--scene=*) scene="${arg#--scene=}" ;;
	--quality=* | --scenario=* | --side=* | --debug | --terrain-viewer) user_args+=("$arg") ;;
	esac
done
if [[ $editor -eq 1 ]]; then
	exec "$GODOT" --path . --editor
fi
scene_path=()
case "$scene" in
"") ;;
staff_map) scene_path=(res://scenes/operational/staff_map.tscn) ;;
battle) scene_path=(res://scenes/battle/battle.tscn) ;;
menu) scene_path=(res://scenes/ui/main_menu.tscn) ;;
arena) scene_path=(res://scenes/battle/arena.tscn) ;;
*)
	echo "Unknown --scene '$scene' (staff_map, battle, menu, arena)" >&2
	exit 2
	;;
esac
# The window opens in the stored mode at once (GameWindow): switching after the load shows the splash in a window.
window_args=()
if ! grep -qsx 'full_screen=false' "${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Eastern Flank/settings.cfg"; then
	window_args=(--fullscreen)
fi
if [[ ${#user_args[@]} -gt 0 ]]; then
	exec "$GODOT" --path . "${window_args[@]}" "${scene_path[@]}" -- "${user_args[@]}"
fi
exec "$GODOT" --path . "${window_args[@]}" "${scene_path[@]}"
