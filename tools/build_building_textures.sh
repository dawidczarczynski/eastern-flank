#!/usr/bin/env bash
# Packs the building style texture layers into assets/textures/buildings/*.res (TASK-196a).
# Run after changing a layer folder or BuildingStyleData.layer_names; commit the .res files.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [[ -x "$HOME/.local/bin/godot" ]]; then
	GODOT="$HOME/.local/bin/godot"
fi
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . --script res://tools/build_building_textures.gd
