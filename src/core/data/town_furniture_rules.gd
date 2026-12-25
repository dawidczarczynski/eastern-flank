class_name TownFurnitureRules
extends Resource
## The numbers of the town street furniture (TASK-274d), data/visuals/town_furniture.tres: where
## TownFurniturePlanner stands lamps on the sidewalks, benches, bins, bus shelters, bollards,
## advertising columns, bike racks, railings, carpet-beating frames and bin shelters. Look data
## only, all lengths in metres. A `size` is (along the item, across it); a `zones` array lists
## TownGroundRules.Zone values.

const PATH := "res://data/visuals/town_furniture.tres"

static var _shipped: TownFurnitureRules

## The sidewalk left free beside an item standing on it.
@export var walk_free_m: float
## The room between an item and another item or a street tree.
@export var gap_m: float

@export_group("Planning")
## Items are placed this far around a chunk too, so that neighbours agree.
@export var margin_m: float
## Roads are read this far around the area that is placed.
@export var road_reach_m: float

@export_group("Lamps")
@export var lamp_behind_kerb_m: float
@export var lamp_size_m: Vector2
@export var lantern_zones: PackedByteArray
## How far a lamp may move along the road to keep off a tree, tried both ways.
@export var lamp_shifts_m: PackedFloat32Array

@export_group("Benches and bins")
@export var bench_zones: PackedByteArray
@export var bench_every_m: float
@export var bench_walk_m: float
@export var bench_size_m: Vector2
@export var square_tags: PackedStringArray
@export var square_inset_m: float
@export var path_bench_off_m: float
@export var bin_zones: PackedByteArray
@export var bin_every_m: float
@export var bin_from_bench_m: float
@export var bin_size_m: Vector2

@export_group("Bus shelters")
@export var shelter_classes: PackedInt32Array
@export var shelter_zones: PackedByteArray
@export var shelter_every_m: float
@export var shelter_junction_m: float
@export var shelter_size_m: Vector2
## A shelter beside a street without a sidewalk: this far off the carriageway's edge.
@export var shelter_off_m: float
## Places along the street tried for a shelter, metres off its slot.
@export var shelter_shifts_m: PackedFloat32Array
@export var village_classes: PackedInt32Array
@export var village_reach_m: float
@export var village_shifts_m: PackedFloat32Array
## The nearest roads of the classes tried for a village shelter.
@export var village_roads_tried: int

@export_group("Bollards")
@export var bollard_zones: PackedByteArray
@export var bollard_every_m: float
@export var bollard_share: float
@export var bollard_stretch_m: float
@export var bollard_off_kerb_m: float
@export var bollard_junction_m: float
@export var bollard_size_m: Vector2

@export_group("Columns, racks, railings")
@export var column_zones: PackedByteArray
@export var column_share: float
@export var column_size_m: Vector2
@export var column_from_junction_m: float
## The second distance tried from the junction, as a multiple of the first.
@export var column_far_factor: float
@export var rack_zones: PackedByteArray
@export var rack_share: float
@export var rack_from_shelter_m: float
@export var rack_size_m: Vector2
@export var railing_class: int
@export var railing_size_m: Vector2
@export var railing_off_kerb_m: float

@export_group("Block estates")
@export var yard_zone: int
@export var block_area_m2: float
## TownGroundRules.Ground values a carpet-beating frame stands on.
@export var frame_ground: PackedByteArray
@export var frame_behind_m: Vector2
@export var frame_size_m: Vector2
@export var blocks_per_bin_shelter: int
@export var bin_shelter_reach_m: float
## Block buildings are grouped within cells of this side.
@export var bin_shelter_cell_m: float
@export var bin_shelter_size_m: Vector2
## A bin shelter is looked for every so many metres along a street, and so many spots are tried.
@export var spot_every_m: float
@export var bin_spots_tried: int
## The street a carpet-beating frame turns its back to, and the places tried: metres sideways and
## shares of the range behind the block.
@export var yard_street_m: float
@export var frame_lateral_m: PackedFloat32Array
@export var frame_depth_shares: PackedFloat32Array
## How far beyond its block's bounds an estate's yard is read, and the farthest an item of the
## yard stands from its block's centre.
@export var yard_context_m: float
@export var yard_reach_m: float


## What is wrong with the table, "" when nothing is.
func problem() -> String:
	var sizes := [
		lamp_size_m,
		bench_size_m,
		bin_size_m,
		shelter_size_m,
		bollard_size_m,
		column_size_m,
		rack_size_m,
		railing_size_m,
		frame_size_m,
		bin_shelter_size_m
	]
	for size: Vector2 in sizes:
		if size.x <= 0.0 or size.y <= 0.0:
			return "a size is not set"
	var zones := [
		lantern_zones,
		bench_zones,
		bin_zones,
		shelter_zones,
		bollard_zones,
		column_zones,
		rack_zones
	]
	for list: PackedByteArray in zones:
		if list.is_empty():
			return "a zone list is empty"
	var spacings := [
		bench_every_m,
		bin_every_m,
		shelter_every_m,
		bollard_every_m,
		bollard_stretch_m,
		spot_every_m,
		bin_shelter_cell_m,
		margin_m,
		road_reach_m,
		yard_reach_m,
		yard_context_m,
		yard_street_m,
		column_far_factor
	]
	for value: float in spacings:
		if value <= 0.0:
			return "a distance is not set"
	if (
		shelter_shifts_m.is_empty()
		or village_shifts_m.is_empty()
		or lamp_shifts_m.is_empty()
		or frame_lateral_m.is_empty()
		or frame_depth_shares.is_empty()
		or village_roads_tried <= 0
		or bin_spots_tried <= 0
	):
		return "a list of places to try is empty"
	return ""


## The shipped rules (load on the main thread before workers ask).
static func shipped() -> TownFurnitureRules:
	if _shipped == null:
		_shipped = load(PATH) as TownFurnitureRules
	return _shipped


## A fresh instance, for tests that change numbers.
static func load_default() -> TownFurnitureRules:
	return ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as TownFurnitureRules
