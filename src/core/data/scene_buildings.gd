class_name SceneBuildings
extends Resource
## The buildings of the ULTRA quality level (TASK-317d): how the facades of Polish estates are laid
## out, their colours, wear and the things on roofs and walls. data/visuals/scene_buildings.tres;
## lengths in metres, colours sRGB. Look data, read by the presentation layer (SceneFacade,
## SceneParts, building_scene.gdshaderinc). HIGH and LOW never load it.
##
## A wall is cut into columns about `pitch` wide and one storey high fields. A **pattern** is a
## string of column letters, repeated along the wall; a letter is an entry of `kinds`: width,
## height, sill above the storey's floor (negative: from its top down), depth behind the wall,
## style (Style), panes across, height of the rail or blind panel at its foot, tone of the opening
## from afar (linear grey), 1 when the painted field of renovated blocks covers the column, the
## letter's place in `letters` of the kind on the ground floor (-1: the same). A **set** is what
## one class of building uses: `pitch`, `base` (plinth), `attic` (wall above the last storey),
## `door` (the letter of the door's column) and the patterns of its sides; a building takes the
## same entry of `front` and `back`. `bay` (optional): the pattern of the balcony stacks the map's
## outline itself has, `bayed` the front and back between them, `short` short pieces of a front,
## `row` the front of a row of houses (one house a turn of the pattern, each with its door).

enum Style { BLANK, WINDOW, LOGGIA, BALCONY, STAIRS, DOOR, SHOP, GATE }
enum Side { FRONT, BACK, SIDE }

const PATH := "res://data/visuals/scene_buildings.tres"
## Uniform array sizes (building_scene.gdshaderinc).
const MAX_KINDS := 24
const MAX_PATTERNS := 96
const MAX_COLUMNS := 256
const KIND_VALUES := 10
## Places in a kind's row.
const K_WIDTH := 0
const K_HEIGHT := 1
const K_SILL := 2
const K_DEPTH := 3
const K_STYLE := 4
const K_PANES := 5
const K_RAIL := 6
const K_TONE := 7
const K_FIELD := 8
const K_GROUND := 9

@export_group("Facades")
@export var letters := ""
@export var kinds: Array[PackedFloat32Array] = []
@export var sets: Dictionary[StringName, Dictionary] = {}
## Share of the blocks insulated and plastered in pastel fields (the others show their panels).
@export_range(0.0, 1.0) var renovated_share := 0.45
@export_range(0.0, 1.0) var lit_share := 0.07
@export_range(0.0, 1.0) var glazed_share := 0.3

## Colours: `wall_colours` and `roof_colours` replace the palettes of BuildingStyleData by kind;
## `field_colours` the painted fields, `rail_colours` balcony rails (each 8 entries).
@export_group("Colours")
@export var wall_colours: Dictionary[StringName, PackedColorArray] = {}
@export var roof_colours: Dictionary[StringName, PackedColorArray] = {}
@export var field_colours := PackedColorArray()
@export var rail_colours := PackedColorArray()
## Limits of a tagged roof colour (HSV saturation and value).
@export var roof_limit := Vector2(0.5, 0.5)

## Wear: strength of the streaks under roof edges and sills, of the dirt above the ground, of the
## smears; tone swing between panels, darkness of the joints.
@export_group("Wear")
@export var wear := Vector4(0.45, 0.5, 0.22, 0.0)
@export var panel_swing := 0.09
@export var joint_dark := 0.4

## Things built as geometry: how far they are drawn, by size (metres of camera distance).
@export_group("Parts")
@export var parts_reach_m := 900.0
@export var large_reach_m := 1900.0
@export var middle_reach_m := 900.0
@export var small_reach_m := 380.0
@export var balcony_reach_m := 1000.0
@export var balcony_depth_m := 1.2
## House fronts from this long on (all pieces that face one way) are rows of houses.
@export var row_front_m := 15.0
@export var parapet_m := Vector2(0.28, 0.5)
## Untagged buildings of at least this many storeys get a flat roof at their full height.
@export var flat_from_storeys := 4
## Width of the paved strip along the walls: blocks, houses.
@export var strip_m := Vector2(1.5, 0.7)

## Built by `prepare`: pattern text -> index (0: blank), and the shader's rows.
var pattern_index := {}
var patterns: Array[Dictionary] = []
var _style: BuildingStyleData


static func shipped() -> SceneBuildings:
	var look := load(PATH) as SceneBuildings
	if look != null and look.patterns.is_empty():
		look.prepare()
	return look


## Index of `letter` in `kinds`.
func kind_of(letter: String) -> int:
	return maxi(letters.find(letter), 0)


## Lists every pattern once per set. Call before sharing the resource between threads.
func prepare() -> void:
	patterns = [
		{"text": "B", "pitch": 3.0, "door": 0, "base": 0.5, "attic": 0.0, "set": &"", "recessed": 0}
	]
	var balcony := _letter_of(Style.BALCONY)
	var loggia := _letter_of(Style.LOGGIA)
	pattern_index = {}
	for name: StringName in sets:
		var entry := sets[name]
		for side: String in ["front", "back", "side", "bay", "bayed", "short", "row"]:
			for text: String in entry.get(side, []):
				var at := _add_pattern(name, text)
				if balcony != "" and loggia != "" and text.contains(balcony):
					patterns[at]["recessed"] = _add_pattern(name, text.replace(balcony, loggia))


## Index of the pattern `text` of set `name`, new or known. "recessed": the same pattern with
## loggias for its balconies (0: it has none).
func _add_pattern(name: StringName, text: String) -> int:
	var key := "%s:%s" % [name, text]
	if not pattern_index.has(key):
		var entry := sets[name]
		pattern_index[key] = patterns.size()
		(
			patterns
			. append(
				{
					"text": text,
					"pitch": float(entry["pitch"]),
					"door": kind_of(entry["door"]),
					"base": float(entry["base"]),
					"attic": float(entry["attic"]),
					"set": name,
					"recessed": 0,
				}
			)
		)
	return pattern_index[key]


## The first letter of `style`; "" when no kind has it.
func _letter_of(style: Style) -> String:
	for k in mini(kinds.size(), letters.length()):
		if int(kinds[k][K_STYLE]) == style:
			return letters[k]
	return ""


func pattern_of(set_name: StringName, text: String) -> int:
	return int(pattern_index.get("%s:%s" % [set_name, text], 0))


## `shipped` with this look's wall and roof palettes (made once).
func style(shipped_style: BuildingStyleData) -> BuildingStyleData:
	if _style == null and shipped_style != null:
		_style = shipped_style.duplicate() as BuildingStyleData
		_style.wall_kind_colours = _palettes(
			_style.wall_kinds, _style.wall_kind_colours, wall_colours
		)
		_style.roof_kind_colours = _palettes(
			_style.roof_kinds, _style.roof_kind_colours, roof_colours
		)
		_style.prepare()
	return _style


static func _palettes(
	names: PackedStringArray, old: Array, new: Dictionary[StringName, PackedColorArray]
) -> Array:
	var out := []
	for k in names.size():
		out.append(new.get(StringName(names[k]), old[k]))
	return out


## "" when the tables fit together, else what is wrong.
func problem() -> String:
	var bad := _kinds_problem()
	if bad == "":
		bad = _patterns_problem()
	if bad == "" and (field_colours.size() != 8 or rail_colours.size() != 8):
		bad = "the colour lists need 8 entries"
	return bad


func _kinds_problem() -> String:
	if kinds.size() != letters.length() or kinds.size() > MAX_KINDS:
		return "%d kinds for %d letters" % [kinds.size(), letters.length()]
	for row in kinds:
		if row.size() != KIND_VALUES:
			return "a kind needs %d values" % KIND_VALUES
	return ""


func _patterns_problem() -> String:
	var columns := 0
	for row in patterns:
		var text: String = row["text"]
		columns += text.length()
		for letter in text:
			if not letters.contains(letter):
				return "unknown letter %s" % letter
	if patterns.size() > MAX_PATTERNS or columns > MAX_COLUMNS:
		return "%d patterns, %d columns" % [patterns.size(), columns]
	for name: StringName in sets:
		if (sets[name]["front"] as Array).size() != (sets[name]["back"] as Array).size():
			return "%s: front and back differ in length" % name
	return ""
