class_name TownFenceRules
extends Resource
## The numbers of the fences and walls, heating pipes, transformer stations and power lines of the
## towns and villages (TASK-274f), data/visuals/town_fences.tres. Look data only, all lengths in
## metres; a `zones` array lists TownGroundRules.Zone values, a `styles` array indices of `styles`,
## a share is 0..1.

const PATH := "res://data/visuals/town_fences.tres"

static var _shipped: TownFenceRules

@export var styles: Array[TownFenceStyle] = []

@export_group("Village fences")
## False leaves out the fences at the houses of `village_zones` and nothing else.
@export var village_fences_enabled := false
@export var village_zones: PackedByteArray
@export var village_share: float
@export var village_styles: PackedByteArray

@export_group("House fences")
@export var town_zones: PackedByteArray
@export var town_share: float
@export var town_styles: PackedByteArray
@export var row_classes: PackedInt32Array
## A house belongs to its nearest road of the classes within this distance.
@export var house_reach_m: float
@export var house_min_m2: float
## Neighbours further apart along the road than this begin a new row.
@export var row_gap_m: float
## The line stands this far from the verge or the sidewalk.
@export var row_off_m: float
## How far a row reaches past its first and last house.
@export var row_end_m: float
@export var house_gate_m: float
## The room of a house fence beside other paving (a driveway, a side road).
@export var row_road_m: float

@export_group("Borders")
## Tags of TownGroundRules.area_tags with their style, another style that half of the areas take
## (the same: none) and the least area.
@export var border_tags: PackedStringArray
@export var border_styles: PackedByteArray
@export var border_other_styles: PackedByteArray
@export var border_min_m2: PackedFloat32Array
## A border on a road, a house or a bed moves inwards by the first of these that is free.
@export var border_shifts_m: PackedFloat32Array
## No further than this share of the root of the area.
@export var border_shift_share: float
@export var border_simplify_m: float
## A side shorter than this moves with its neighbours.
@export var border_short_side_m: float
## The room left on each side of a road that crosses (the gap is road width + twice this).
@export var road_side_m: float
## The gate towards the nearest road.
@export var gate_m: float
@export var gate_reach_m: float
## A fence this near to a higher one of another area is left out.
@export var shared_m: float

@export_group("Schools")
@export var school_types: PackedStringArray
@export var school_style: int
@export var school_off_m: float
## A side with less room than this has no fence.
@export var school_room_m: float
## The least share of the rectangle that must stand.
@export var school_min_share: float
## The share of a side that must be free at a distance.
@export var school_clear_share: float

@export_group("Yard walls")
@export var yard_zones: PackedByteArray
@export var yard_classes: PackedInt32Array
@export var yard_styles: PackedByteArray
@export var yard_gap_m: float
@export var yard_passage_m: float
## A building this near to the paving stands on the street.
@export var yard_front_m: float
## The room between a yard wall and its two buildings, and the paving; its shortest piece.
@export var yard_touch_m: float
@export var yard_road_m: float
@export var yard_piece_m: float

@export_group("All lines")
## The room to buildings, railway beds and water.
@export var clear_m: float
@export var min_piece_m: float
## Lines are parted at corners sharper than this.
@export var corner_deg: float
## The room every fence, wall and pipe keeps beside lamps and street furniture, sheds, play things
## and beds (from their middle), street trees, graves, clipped hedges and older lines.
@export var item_room_m: float
@export var place_room_m: float
@export var tree_room_m: float
@export var grave_room_m: float
@export var hedge_room_m: float
@export var line_room_m: float

@export_group("Heating pipes")
@export var pipe_zones: PackedByteArray
@export var pipe_estate_zone: int
@export var pipe_estate_m: float
@export var pipe_classes: PackedInt32Array
@export var pipe_stretch_m: float
@export var pipe_share: float
@export var pipe_off_m: float
## Between two supports, their height, the diameter with its insulation, the distance of the two
## pipes from their middle.
@export var pipe_step_m: float
@export var pipe_height_m: float
@export var pipe_diameter_m: float
@export var pipe_spread_m: float
@export var pipe_min_m: float
@export var portal_height_m: float
@export var portal_longest_m: float
## The frame at each end of a portal: metres inside its end, metres beside the pipes.
@export var portal_frame_m: Vector2
## The shortest stretch on supports between two portals.
@export var pipe_part_m: float
## The concrete chamber both ends go down into: along, across, height.
@export var pipe_chamber_m: Vector3

@export_group("Transformer stations")
@export var transformer_zones: PackedByteArray
@export var transformer_cell_m: float
## The least distance to a transformer of the data, and between two stations (at most a cell).
@export var transformer_apart_m: float
@export var transformer_between_m: float
## No station stands in an area with one of these tags.
@export var transformer_off_tags: PackedStringArray
@export var transformer_types: PackedStringArray
@export var transformer_classes: PackedInt32Array
@export var transformer_off_m: float
@export var transformer_every_m: float
@export var transformer_tries: int
@export var kiosk_size_m: Vector3
@export var tower_size_m: Vector3

## The room of poles and stations beside the paving, of poles beside buildings, of stations beside
## buildings and other things, of both beside fences.
@export var supply_road_m: float
@export var pole_solid_m: float
@export var station_room_m: float
@export var supply_line_m: float

@export_group("Power lines")
@export var pole_zones: PackedByteArray
@export var pole_classes: PackedInt32Array
@export var pole_every_m: float
@export var pole_off_m: float
## Tried in turn when the place is taken: metres along the road, then further from it.
@export var pole_shifts_m: PackedFloat32Array
@export var pole_out_m: PackedFloat32Array
## No pole stands further from its place on the middle of the street.
@export var pole_reach_m: float
@export var pole_height_m: float
@export var pole_radius_m: float
@export var pole_apart_m: float
## The poles of a crossing street of a lower number stand at most this far from its middle.
@export var pole_street_m: float
@export var wood_share: float
## Two poles closer or further apart than this carry no wire.
@export var span_shortest_m: float
@export var span_longest_m: float
## The room of the outer wires beside a building.
@export var wire_house_m: float
## Heights of the cross arm, distances of the wires from the pole's middle.
@export var wire_height_m: float
@export var wire_across_m: PackedFloat32Array
## Sag of a span of pole_every_m and its limits.
@export var sag_m: float
@export var sag_range_m: Vector2
@export var wire_over_road_m: float
@export var wire_segments: int

@export_group("Drawing")
@export var fence_range_m: float
@export var wall_range_m: float
@export var supply_range_m: float
@export var pole_range_m: float
@export var wire_range_m: float
## The reach of the chunk layer of the poles, stations and pipes. It builds half as far again, which
## covers pole_range_m; no further than the street furniture's, whose plans it reads.
@export var supply_ring_m: float
## The ground is read this often along a line.
@export var ground_step_m: float


## What is wrong with the table, "" when nothing is.
func problem() -> String:
	for part: String in [_style_problem(), _border_problem(), _number_problem()]:
		if part != "":
			return part
	return ""


func _style_problem() -> String:
	for style in styles:
		if style == null:
			return "a style is missing"
		if style.problem() != "":
			return style.problem()
		if style.also >= styles.size():
			return "%s: no such style" % style.name
	var used := PackedByteArray([maxi(school_style, 0)])
	for list: PackedByteArray in [
		village_styles, town_styles, border_styles, border_other_styles, yard_styles
	]:
		if list.is_empty():
			return "a style list is empty"
		used.append_array(list)
	for index in used:
		if index >= styles.size():
			return "no style %d" % index
	return ""


func _border_problem() -> String:
	for count: int in [border_styles.size(), border_other_styles.size(), border_min_m2.size()]:
		if count != border_tags.size():
			return "the border columns differ in length"
	return ""


func _number_problem() -> String:
	for share: float in [village_share, town_share, pipe_share, wood_share, school_min_share]:
		if share < 0.0 or share > 1.0:
			return "a share is not 0..1"
	for list: Variant in [
		village_zones,
		town_zones,
		yard_zones,
		pipe_zones,
		transformer_zones,
		pole_zones,
		row_classes,
		yard_classes,
		pipe_classes,
		transformer_classes,
		pole_classes,
		border_shifts_m,
		pole_shifts_m,
		pole_out_m,
		wire_across_m
	]:
		if list.is_empty():
			return "a list is empty"
	for value: float in _lengths():
		if value <= 0.0:
			return "a distance is not set"
	if transformer_between_m > transformer_cell_m:
		return "stations are kept apart by more than a cell"
	if sag_range_m.x > sag_range_m.y or transformer_tries <= 0 or wire_segments <= 0:
		return "a power line or transformer number is not set"
	return ""


func _lengths() -> PackedFloat32Array:
	return PackedFloat32Array(
		[
			house_reach_m,
			row_gap_m,
			row_off_m,
			house_gate_m,
			row_road_m,
			road_side_m,
			gate_m,
			gate_reach_m,
			school_off_m,
			school_room_m,
			yard_gap_m,
			yard_passage_m,
			clear_m,
			min_piece_m,
			corner_deg,
			item_room_m,
			place_room_m,
			tree_room_m,
			grave_room_m,
			hedge_room_m,
			line_room_m,
			border_short_side_m,
			yard_touch_m,
			yard_road_m,
			yard_piece_m,
			portal_frame_m.x,
			pipe_part_m,
			pipe_chamber_m.x,
			transformer_between_m,
			supply_road_m,
			pole_solid_m,
			station_room_m,
			supply_line_m,
			pole_street_m,
			span_shortest_m,
			wire_house_m,
			pipe_stretch_m,
			pipe_off_m,
			pipe_step_m,
			pipe_height_m,
			pipe_diameter_m,
			portal_height_m,
			transformer_cell_m,
			transformer_every_m,
			kiosk_size_m.x,
			tower_size_m.x,
			pole_every_m,
			pole_reach_m,
			pole_height_m,
			pole_radius_m,
			pole_apart_m,
			span_longest_m,
			wire_height_m,
			sag_range_m.x,
			fence_range_m,
			wall_range_m,
			supply_range_m,
			pole_range_m,
			wire_range_m,
			supply_ring_m,
			ground_step_m
		]
	)


## The shipped rules (load on the main thread before workers ask).
static func shipped() -> TownFenceRules:
	if _shipped == null:
		_shipped = load(PATH) as TownFenceRules
	return _shipped


## A fresh instance, for tests that change numbers.
static func load_default() -> TownFenceRules:
	return ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as TownFenceRules
