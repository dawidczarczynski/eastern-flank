class_name RealParcelLook
extends Resource
## The look numbers of the real field parcels (TASK-215b, ADR 0032; RealParcels, ParcelFill,
## TerrainGround, ScatterPlanner.plan_hedges), kept as data/fields/real_parcels.tres. Look data
## only: the simulation never reads it.

const DEFAULT_PATH := "res://data/fields/real_parcels.tres"
## The fields of the operational map's battles (TASK-350): no parcel polygons, all of it filled.
const OPEN_LAND_PATH := "res://data/fields/open_land_parcels.tres"

## OSM polygons larger than this are cut across their long axis into parcels of equal area
## (ceil(area / large_parcel_ha)).
@export var large_parcel_ha: float = 5.0
## Open land without an OSM polygon is filled with procedural parcels (ParcelFill): field systems
## of a jittered grid of fill_cell_m (jitter as a share of it), each with one direction (the nearest
## OSM parcel's, else hashed), recursively split across their longer side into parcels of about
## fill_target_ha (x 1 +- fill_size_spread); pieces under min_parcel_ha are dropped.
@export var fill_cell_m: float = 650.0
@export_range(0.0, 0.5) var fill_jitter: float = 0.35
@export var fill_target_ha: float = 4.0
@export_range(0.0, 0.9) var fill_size_spread: float = 0.6
@export var min_parcel_ha: float = 0.15
## Long narrow fields (TASK-350): blocks under fill_block_ha are cut lengthwise while a strip stays
## at most this many times longer than wide (0: across the longer side only, squarish fields).
@export var fill_strip_ratio: float = 0.0
@export var fill_block_ha: float = 12.0
## Share of the field systems with big fields, and how many times fill_target_ha theirs are.
@export_range(0.0, 1.0) var fill_big_share: float = 0.0
@export var fill_big_scale: float = 4.0
## Share of the fill fields that are meadow or green cereal (RealParcels.MEADOW_SHARES).
@export_range(0.0, 1.0) var fill_meadow_share: float = 0.0
## Share of the field system borders and of the inner parcel splits that carry a hedge (balk and
## a tree line).
@export_range(0.0, 1.0) var system_hedge_share: float = 0.7
@export_range(0.0, 1.0) var split_hedge_share: float = 0.3
## Share of the inner splits that are a grassy balk (TASK-350).
@export_range(0.0, 1.0) var split_balk_share: float = 0.0
## The cover of the hedges and of the balks (FieldBelts, TASK-350): shares per FieldBelts.Cover (old
## trees, mixed belt, thicket, bushes, grass) and the shortest and longest stretch of one cover in
## metres. Without shares a hedge is one even row of trees.
@export var hedge_covers := PackedFloat32Array()
@export var balk_covers := PackedFloat32Array()
@export var cover_length_m := Vector2(45.0, 170.0)
## Share of the roadside tree lines with old wide trees and with none, where hedges have covers.
@export_range(0.0, 1.0) var road_old_share: float = 0.0
@export_range(0.0, 1.0) var road_bare_share: float = 0.0
## The green of the farmsteads (FarmGreen, TASK-350; farm_distance_m 0: none): the ground area of a
## farmhouse (smallest, largest, m2), the least distance between two farms and the most buildings
## within it, the yard's width, the size of an orchard (along the rows, across them) and its row
## distance, and the length of the wind break and the share of the farms with one. Metres.
@export var farm_distance_m: float = 0.0
@export var farm_house_m2 := Vector2(60.0, 500.0)
@export var farm_buildings_max: int = 14
@export var farm_yard_m: float = 11.0
@export var farm_orchard_min_m := Vector2(22.0, 14.0)
@export var farm_orchard_max_m := Vector2(48.0, 30.0)
@export var farm_row_m: float = 7.0
@export var farm_break_m: float = 55.0
@export_range(0.0, 1.0) var farm_break_share: float = 0.6
## No farm where buildings cover more than `farm_built_max` of the ground within `farm_town_m`
## metres (a town); room between a wind break's trees and every building, metres.
@export var farm_town_m: float = 120.0
@export_range(0.0, 1.0) var farm_built_max: float = 0.12
@export var farm_crown_m: float = 9.0
## Width (m) of the pale balk drawn along a track edge.
@export var track_m: float = 7.0
## Tree line along the hedges (ScatterPlanner.plan_hedges): one item every hedge_step_m, a gap
## with hedge_gap_chance, a tree (else a shrub) with hedge_tree_chance.
@export var hedge_step_m: float = 12.0
@export_range(0.0, 1.0) var hedge_gap_chance: float = 0.2
@export_range(0.0, 1.0) var hedge_tree_chance: float = 0.7
## Satellite colour on a real parcel: the share of the layer's hue (at the crop's luminance) at
## every distance, instead of the layer's own colour far away (which blurs the edges and washes
## out the contrast); and the crop tint / saturation of the real-scale look while real parcels show.
@export_range(0.0, 1.0) var satellite_hue: float = 0.15
@export_range(0.0, 1.0) var crop_tint: float = 0.12
@export var crop_saturation: float = 1.2


## The shipped look (ResourceLoader caches it).
static func load_default() -> RealParcelLook:
	return load(DEFAULT_PATH) as RealParcelLook


static func load_open_land() -> RealParcelLook:
	return load(OPEN_LAND_PATH) as RealParcelLook
