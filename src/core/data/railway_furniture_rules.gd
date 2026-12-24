class_name RailwayFurnitureRules
extends Resource
## Rules of what stands along a railway on the real scale (TASK-219c),
## data/visuals/railway_furniture_rules.tres: catenary, signals, level crossings, platforms,
## lanterns, fences. Lengths in metres. Look values: none of them touches a game rule; no number of
## RailwayFurniturePlanner lives in code.

const DEFAULT_PATH := "res://data/visuals/railway_furniture_rules.tres"

@export_group("Catenary")
@export var mast_spacing_m: float = 60.0
## From the centre of the track it serves.
@export var mast_offset_m: float = 3.2
@export var mast_height_m: float = 7.0
## Every n-th place on a double track is a portal over both tracks.
@export var portal_every: int = 4
## Contact wire and, at the masts, the wire that carries it, over the rails.
@export var contact_wire_m: float = 5.2
@export var carrier_wire_m: float = 6.4
@export var carrier_sag_m: float = 0.7

@export_group("Signals")
@export var signal_distance_m: float = 200.0
@export var signal_offset_m: float = 3.0
@export var signal_height_m: float = 4.6
## Two signals of one direction are at least this far apart along a line.
@export var signal_apart_m: float = 250.0

@export_group("Level crossings")
## Roads up to this class get panels and barriers at every crossing at grade; lesser ones only at a
## crossing on record, with a cross sign and no barrier.
@export var barrier_max_class: int = 4
## Panels reach this far beyond the outer rails.
@export var panel_margin_m: float = 0.9
## Barriers and signs stand this far before the outermost bed.
@export var barrier_setback_m: float = 2.5
@export var barrier_offset_m: float = 0.7
@export var barrier_length_m: float = 4.0

@export_group("Stations")
@export var platform_length_m: float = 120.0
@export var platform_width_m: float = 3.0
@export var platform_height_m: float = 0.9
## Free of the ballast's edge.
@export var platform_gap_m: float = 0.1
## How far along the line the platforms may move from the station's point to find room, and how far
## from the point a track may lie.
@export var platform_shift_m: float = 160.0
@export var station_reach_m: float = 120.0
@export var lamp_spacing_m: float = 30.0

@export_group("Line side")
## A lantern stands this far beside a siding's end on a line.
@export var lantern_offset_m: float = 2.4
## Wire fences in settlements, from the outer track's centre (farther where a slope is wider).
@export var fence_offset_m: float = 7.0
@export var fence_height_m: float = 1.5
@export var fence_post_m: float = 3.0
@export var boundary_spacing_m: float = 100.0

@export_group("View")
@export var visibility_m: float = 900.0
@export var line_visibility_m: float = 600.0


static func load_default() -> RailwayFurnitureRules:
	return load(DEFAULT_PATH) as RailwayFurnitureRules
