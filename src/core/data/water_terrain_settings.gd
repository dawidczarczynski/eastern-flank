class_name WaterTerrainSettings
extends Resource
## Numbers of the render heightfield and of the terrain shaped by the water (TASK-223d, ADR 0034
## decisions 2, 3): the lattice and its smoothing, the river cross-section (bed, bank, floodplain)
## and the lake shore. data/map/water_terrain.tres. Metres unless stated otherwise; bank heights,
## steepness and cut banks come from the WaterNetwork reach (WaterNetworkSettings).

const PATH := "res://data/map/water_terrain.tres"

static var _shipped: WaterTerrainSettings

## Lattice step of the render heightfield and its chunk side in cells.
@export var cell_m := 25.0
@export var chunk_cells := 32
## The DEM (one height per 250 m tile) is box-blurred `smoothing_passes` times with this radius,
## so no tile shape is left in the relief.
@export var smoothing_m := 75.0
@export var smoothing_passes := 2
## The bed is flat across this share of the water width (the middle third) and rises to the
## surface exactly at the water edge.
@export var bed_flat_share := 1.0 / 3.0
## A bank top is at least this high above the surface (no bank lies under the water).
@export var min_bank_m := 0.2
## Floodplain on the inner side of a bend: at most `floodplain_max_m` above the surface over a
## width of `floodplain_width_factor` x the water width, clamped to the two limits.
@export var floodplain_max_m := 1.5
@export var floodplain_width_factor := 4.0
@export var floodplain_min_width_m := 20.0
@export var floodplain_max_width_m := 250.0
## Past the bank top (or the floodplain) the shaped ground blends back into the DEM over this.
@export var fade_m := 40.0
## Lake bed: falls `lake_shore_slope` (rise over run) from the shoreline to `lake_max_depth_m`
## below the level; land around a lake rises `lake_bank_slope` from the shoreline to
## `lake_bank_m` above it, then blends into the DEM over `fade_m`.
@export var lake_shore_slope := 0.06
@export var lake_max_depth_m := 3.0
@export var lake_bank_m := 0.3
@export var lake_bank_slope := 0.05
## A lake whose level (from the data: OSM `ele` or a finer DEM) lies far off the smoothed DEM around
## it blends its bank back into the DEM over a longer run than `fade_m`, so that no blend is steeper
## than this (rise over run) – a gentle rise or hollow instead of a plateau with a cut edge
## (TASK-247) – but never over more than `lake_fade_max_m`.
@export var lake_fade_max_slope := 0.15
@export var lake_fade_max_m := 250.0
## Carving of the drawn mesh beside a river (WaterTerrain.drawn_height_at): a vertex is lowered to
## the water surface within `carve_full_steps` mesh steps of the water edge, less out to
## `carve_fade_steps`, by at most `carve_max_m`.
@export var carve_full_steps := 1.0
@export var carve_fade_steps := 2.0
@export var carve_max_m := 3.0
## A channel narrower than this many mesh steps has no bed on the drawn mesh: a vertex in its water
## lies at the surface (a deeper vertex would pull a trough a mesh step wider than the water under
## the flat water strip, which then hangs over the ground).
@export var bed_min_steps := 2.0
## Side of a cell of the reach segment index, metres.
@export var index_cell_m := 100.0
## The water model of an authored map covers the map and this many world units around it
## (TASK-226a, MapRing): the view's whole ring – the off-map margin of the playable mesh
## (MapView.EXTENT 6) and the backdrop ring (MapView.BACKDROP_WIDTH 14) – plus one unit.
@export var ring_margin_units := 21.0


static func shipped() -> WaterTerrainSettings:
	if _shipped == null:
		_shipped = load(PATH) as WaterTerrainSettings
	return _shipped


## Width of the floodplain beside water `width_m` wide.
func floodplain_width(width_m: float) -> float:
	return clampf(width_m * floodplain_width_factor, floodplain_min_width_m, floodplain_max_width_m)


## Distance from a shoreline within which the lake shore profile applies (bed and bank), at least
## one and a half cells so that a cell without shore edges lies wholly in or out of the water.
func shore_band_m() -> float:
	var bed_run := lake_max_depth_m / maxf(lake_shore_slope, 1e-6)
	var bank_run := lake_bank_m / maxf(lake_bank_slope, 1e-6) + fade_m
	return maxf(maxf(bed_run, bank_run), cell_m * 1.5)


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	var checks := [
		[
			cell_m > 0.0 and chunk_cells >= 4 and index_cell_m > 0.0,
			"lattice numbers must be positive"
		],
		[smoothing_m >= 0.0 and smoothing_passes >= 0, "smoothing must not be negative"],
		[ring_margin_units >= 0.0, "ring_margin_units must not be negative"],
		[
			(
				carve_full_steps >= 0.0
				and (
					carve_fade_steps >= carve_full_steps
					and carve_max_m >= 0.0
					and bed_min_steps >= 0.0
				)
			),
			"carve numbers out of range"
		],
		[bed_flat_share >= 0.0 and bed_flat_share < 1.0, "bed_flat_share must be in [0, 1)"],
		[
			floodplain_max_m > 0.0 and floodplain_min_width_m <= floodplain_max_width_m,
			"floodplain numbers out of range"
		],
		[
			(
				lake_shore_slope > 0.0
				and lake_bank_slope > 0.0
				and lake_max_depth_m > 0.0
				and lake_fade_max_slope > 0.0
				and lake_fade_max_m >= fade_m
			),
			"lake shore numbers must be positive (lake_fade_max_m at least fade_m)"
		],
		[fade_m > 0.0 and min_bank_m >= 0.0, "fade_m must be positive, min_bank_m not negative"],
	]
	for check: Array in checks:
		if not check[0]:
			return check[1]
	return ""
