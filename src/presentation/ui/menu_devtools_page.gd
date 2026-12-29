class_name MenuDevtoolsPage
extends MenuPage
## Main menu of a debug run (`--debug`): the developer's benches and switches, not translated. Add
## new devtools here.

signal scene_requested(path: String)
signal terrain_viewer_requested

const ARENA_SCENE := "res://scenes/battle/arena.tscn"
const HUD_PARTS_SCENE := "res://scenes/ui/hud_parts.tscn"
const DEV_TUNABLES_SCRIPT := "res://src/presentation/dev_tunables.gd"
const LOOK_PRESET_SCRIPT := "res://src/presentation/look_preset.gd"
const FPS_OVERLAY_SCRIPT := "res://src/presentation/fps_overlay.gd"
const SWITCH_WIDTH := 340.0

var arena := HudButton.new("Arena")
var terrain := HudButton.new("Terrain viewer")
var hud_parts := HudButton.new("HUD v4 parts")
## Switches: graphics quality (Auto / LOW / HIGH / ULTRA, lit when forced), look preset (lit when
## not the default), FPS overlay, water errors.
var _quality_row: StaffMapWindow.ToggleRow
var _look_row: StaffMapWindow.ToggleRow
var _fps_row: StaffMapWindow.ToggleRow
var _water_row: StaffMapWindow.ToggleRow
## Vehicle-level battles (TASK-281): companies expand into vehicles / squads in battles built later.
var _vehicle_row: StaffMapWindow.ToggleRow
var _map_row: StaffMapWindow.ToggleRow


func _init() -> void:
	super()
	_title().text = "Devtools"
	var tools := HBoxContainer.new()
	column.add_child(tools)
	arena.pressed.connect(func() -> void: scene_requested.emit(ARENA_SCENE))
	terrain.pressed.connect(terrain_viewer_requested.emit)
	hud_parts.pressed.connect(func() -> void: scene_requested.emit(HUD_PARTS_SCENE))
	for button: HudButton in [arena, terrain, hud_parts]:
		tools.add_child(button)
	# Switches (TASK-186b): kept in DevTunables, they count once the arena is open.
	_quality_row = _add_switch("Graphics quality", _on_quality)
	_look_row = _add_switch("Look preset", _on_look)
	_fps_row = _add_switch("FPS overlay", _on_fps)
	_water_row = _add_switch("Water errors", _on_water)
	_vehicle_row = _add_switch("Vehicle-level units", switch_vehicle_units)
	_map_row = _add_switch("HUD v4 map", _on_hud_v4_map)
	add_child((load(FPS_OVERLAY_SCRIPT) as GDScript).new() as Label)


func first_focus() -> Control:
	return arena


func refresh_texts() -> void:
	var dev := _dev_tunables()
	var quality_names := ["AUTO", "LOW", "HIGH", "ULTRA"]
	var quality := int(dev.quality_choice)
	_quality_row.set_value(quality != 0, quality_names[quality])  # 0 = DevTunables.QualityChoice.AUTO
	var default_look: StringName = (load(LOOK_PRESET_SCRIPT) as GDScript).get("DEFAULT_PRESET")
	_look_row.set_value(dev.look_name != default_look, String(dev.look_name).to_upper())
	_fps_row.set_on(dev.fps_overlay)
	_water_row.set_on(dev.water_errors)
	_vehicle_row.set_on(dev.call("vehicle_units"))
	_map_row.set_on(GameSettings.load_hud_v4_map())


func switch_vehicle_units() -> void:
	var dev := _dev_tunables()
	dev.call("set_vehicle_units", not dev.call("vehicle_units"))
	refresh_texts()


## The HUD toggle row (box, name, state word) without a key cap.
func _add_switch(label: String, handler: Callable) -> StaffMapWindow.ToggleRow:
	var row := StaffMapWindow.toggle_row(label.to_upper(), "")
	row.custom_minimum_size.x = SWITCH_WIDTH
	row.pressed.connect(handler)
	column.add_child(row)
	return row


## DevTunables, LookPreset and FpsOverlay are only needed on this page. They are loaded by path when
## used: naming them in this script would load the battle code with the menu (seconds).
func _dev_tunables() -> GDScript:
	return load(DEV_TUNABLES_SCRIPT) as GDScript


func _on_quality() -> void:
	var dev := _dev_tunables()
	dev.quality_choice = (int(dev.quality_choice) + 1) % 4
	refresh_texts()


func _on_look() -> void:
	var dev := _dev_tunables()
	var looks: Array = (load(LOOK_PRESET_SCRIPT) as GDScript).get("PRESETS").keys()
	dev.look_name = looks[(looks.find(dev.look_name) + 1) % looks.size()]
	dev.battle_overrides = true
	dev.apply_look()
	refresh_texts()


func _on_fps() -> void:
	var dev := _dev_tunables()
	dev.fps_overlay = not dev.fps_overlay
	refresh_texts()


func _on_hud_v4_map() -> void:
	GameSettings.save_hud_v4_map(not GameSettings.load_hud_v4_map())
	refresh_texts()


func _on_water() -> void:
	var dev := _dev_tunables()
	dev.water_errors = not dev.water_errors
	refresh_texts()
