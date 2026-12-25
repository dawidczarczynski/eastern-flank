class_name TownPavingRules
extends Resource
## The numbers of the town paving (TASK-274b): sidewalks, kerbs, street bays, cycle and park paths
## and car park markings per town zone (TownGroundRules.Zone, ADR 0048) and road class.
## data/visuals/town_paving.tres. Look only: no game rule reads it. All lengths are metres.
## Arrays named `*_by_zone` and `walk_class_*` have one entry per Zone.

## Surface of a sidewalk (the order of the shader's `walk_*` tables, road.gdshader).
enum Walk { SETTS, SLABS, PAVERS, ASPHALT }
## Which sides of a street have a sidewalk.
enum Sides { NONE, ONE, BOTH }

const PATH := "res://data/visuals/town_paving.tres"
## Road classes that may have a sidewalk.
const FIRST_CLASS := 2
const LAST_CLASS := 4

static var _shipped: TownPavingRules
static var _load_mutex := Mutex.new()

## Sidewalk width per zone for road class 2, 3 and 4 (0 = none).
@export var walk_class_2: PackedFloat32Array
@export var walk_class_3: PackedFloat32Array
@export var walk_class_4: PackedFloat32Array
@export var sides_by_zone: PackedByteArray
@export var surface_by_zone: PackedByteArray
## 1 where a street (classes 2-5) has no earth verge.
@export var clean_edge_by_zone: PackedByteArray
## 1 where only cycle paths and the paved foot ways of the parks are drawn.
@export var drop_foot_ways_by_zone: PackedByteArray

## A sidewalk narrows to this before a footprint and stops where even that does not fit.
@export var walk_min_m := 1.2
## A piece of sidewalk shorter than this is left out unless it fills the whole run.
@export var walk_shortest_m := 8.0
## A sidewalk changes its width by `change_width_m` over `change_m`, and the place of its line by as
## much over `ease_m` (green strips, a road that becomes wider).
@export var change_m := 4.0
@export var change_width_m := 3.0
@export var ease_m := 18.0
## Kerb between the carriageway and the sidewalk.
@export var kerb_m := 0.15

## Green strip between kerb and sidewalk: 1 per zone that has it, up to this road class, where the
## next footprint is at least `strip_room_m` from the carriageway.
@export var strip_by_zone: PackedByteArray
@export var strip_last_class := 3
@export var strip_m := 2.0
@export var strip_room_m := 8.0
## The room must hold this far along the street in both directions (no strip that comes and goes).
@export var strip_hold_m := 20.0

## Street bays: 1 per zone that has them, the share of the class 4 stretches, their size and the
## distance they keep from a junction.
@export var bays_by_zone: PackedByteArray
@export var bay_class := 4
@export var bay_share := 0.4
@export var bay_depth_m := 2.5
@export var bay_length_m := 6.0
@export var bay_junction_m := 14.0

## One-sided sidewalk: buildings this close to the road count for a side.
@export var side_look_m := 30.0
## A foot way this close to the sidewalk of a large village is dropped.
@export var village_drop_m := 8.0
## Two one-way carriageways this close have no sidewalk between them.
@export var median_m := 15.0
## The kerb is lowered this far to both sides of a zebra crossing.
@export var lowered_m := 2.5

@export var cycle_m := 2.0
## The bicycle painted on a cycle path: its size (across, along), the metres from one to the next
## and the distance it keeps from a junction (TownCyclePaths).
@export var cycle_symbol_m := Vector2(1.0, 1.7)
@export var cycle_symbol_every_m := 40.0
@export var cycle_symbol_junction_m := 5.0
@export var park_path_m := 2.0
## TownGroundRules.area_tags of the parks that keep their foot ways.
@export var park_tags: PackedStringArray
## Areas with bays, and all areas with a kerb line along their outline.
@export var parking_tags: PackedStringArray
@export var kerb_line_tags: PackedStringArray
@export var parking_min_m2 := 300.0
@export var parking_bay_m := Vector2(2.5, 5.0)
@export var parking_lane_m := 6.0
@export var kerb_line_m := 0.3

## Per Walk: the ground texture folder (TerrainTextures), its real size, mean colour and kerb.
@export var walk_layers: PackedStringArray
@export var walk_repeat_m: PackedFloat32Array
@export var walk_colours: PackedColorArray
@export var kerb_colours: PackedColorArray
## The asphalt of a cycle path, a little lighter than a carriageway's.
@export var cycle_path_colour := Color(0.47, 0.475, 0.48)
## Unpaved service roads of a town.
@export var gravel_colour := Color(0.46, 0.44, 0.39)
@export var bay_line_m := 0.1


static func shipped() -> TownPavingRules:
	if _shipped == null:
		# Loaded outside the lock: a load on a worker may wait for the main thread.
		var made := load(PATH) as TownPavingRules
		_load_mutex.lock()
		if _shipped == null:
			_shipped = made
		_load_mutex.unlock()
	return _shipped


## Sidewalk width of a road of `class_id` in `zone`; 0 = none.
func walk_width_m(zone: int, class_id: int) -> float:
	match class_id:
		2:
			return walk_class_2[zone]
		3:
			return walk_class_3[zone]
		4:
			return walk_class_4[zone]
	return 0.0


## The widest strip beside the carriageway of a road of `class_id` in `zone` that may be paved.
func reach_m(zone: int, class_id: int) -> float:
	var width := walk_width_m(zone, class_id)
	if width <= 0.0:
		return 0.0
	var beside := 0.0
	if strip_by_zone[zone] != 0 and class_id <= strip_last_class:
		beside = strip_m
	if bays_by_zone[zone] != 0 and class_id == bay_class:
		beside = maxf(beside, bay_depth_m)
	return width + beside


## The widest `reach_m` of `class_id` in any zone.
func widest_reach_m(class_id: int) -> float:
	var widest := 0.0
	for zone in walk_class_2.size():
		widest = maxf(widest, reach_m(zone, class_id))
	return widest


## Indices into TownGroundRules.area_tags of `tags`.
static func kinds_of(tags: PackedStringArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	var all := TownGroundRules.shipped().area_tags
	for tag in tags:
		var at := all.find(tag)
		if at > 0:
			out.append(at)
	return out


## "" when every table has a row per zone and surface, else what is wrong.
func problem() -> String:
	var zones := TownGroundRules.Zone.size()
	for column: StringName in [
		&"walk_class_2",
		&"walk_class_3",
		&"walk_class_4",
		&"sides_by_zone",
		&"surface_by_zone",
		&"clean_edge_by_zone",
		&"drop_foot_ways_by_zone",
		&"strip_by_zone",
		&"bays_by_zone"
	]:
		if len(get(column)) != zones:
			return "%s: %d rows for %d zones" % [column, len(get(column)), zones]
	for column: StringName in [&"walk_layers", &"walk_repeat_m", &"walk_colours", &"kerb_colours"]:
		if len(get(column)) != Walk.size():
			return "%s: %d rows for %d surfaces" % [column, len(get(column)), Walk.size()]
	for tags: PackedStringArray in [park_tags, parking_tags, kerb_line_tags]:
		if tags.is_empty() or kinds_of(tags).size() != tags.size():
			return "unknown area tag in %s" % [tags]
	if cycle_symbol_every_m <= cycle_symbol_m.y or cycle_symbol_m.x > cycle_m:
		return "the bicycle of a cycle path does not fit"
	if walk_min_m <= kerb_m or change_m <= 0.0:
		return "the narrowest sidewalk is no wider than its kerb"
	return ""
