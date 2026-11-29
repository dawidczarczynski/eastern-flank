class_name WaterBankSettings
extends Resource
## Thresholds of the bank materials and the water meshes (TASK-223e, ADR 0034 decision 4):
## which ground a bank gets from its slope and context, and how far the water surface reaches
## beyond the channel. data/map/water_banks.tres. Look data, read by the presentation layer.

const PATH := "res://data/map/water_banks.tres"

static var _shipped: WaterBankSettings

## A bank at least this steep (degrees from the horizontal) is exposed soil / clay; the soil share
## rises from `soil_fade_deg` below it to full at it.
@export var soil_slope_deg := 30.0
@export var soil_fade_deg := 8.0
## Reeds (wet, marshy ground): flat banks (at most this slope) of shallow water (at most this
## deep, metres) on rivers and lakes.
@export var reed_max_slope_deg := 10.0
@export var reed_max_depth_m := 0.6
## Share of the marsh ground (mud + grass) on a reedy bank.
@export var reed_strength := 0.85
## Sand only on point bars (the inner side of a bend, not a cut bank) at most this steep.
@export var sand_max_slope_deg := 12.0
@export var sand_strength := 0.4
## Gentle banks keep their grass; the waterline itself gets this share of wet mud.
@export var wet_edge_mud := 0.3
## Slope probe distance, metres (central difference of the shaped ground).
@export var slope_probe_m := 2.0
## A river's water mesh reaches this far beyond the channel on each side (metres) so the terrain
## cuts the shoreline, plus `mesh_margin_share` of the half width.
@export var mesh_margin_m := 4.0
@export var mesh_margin_share := 0.5
## A lake's water mesh is grown by this much past its shoreline, metres.
@export var lake_margin_m := 6.0
## Catmull-Rom smoothing: subdivisions per reach segment (more on long segments: one per
## `smooth_step_m` of length, at most `smooth_max`).
@export var smooth_step_m := 12.0
@export var smooth_max := 8
## Water is drawn on the ground only where the drawn ground lies at the water level within this
## many metres, plus `ground_tol_per_px_m` per metre one screen pixel covers (a far, coarse mesh
## cannot follow a stream; up close the carved mesh does).
@export var ground_tol_m := 0.3
@export var ground_tol_per_px_m := 3.0
## Bank detail along the shoreline, as a share of the half width (never more than 0.1).
@export var detail_share := 0.1


static func shipped() -> WaterBankSettings:
	if _shipped == null:
		_shipped = load(PATH) as WaterBankSettings
	return _shipped


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if soil_slope_deg <= soil_fade_deg or soil_fade_deg <= 0.0:
		return "soil_slope_deg must exceed soil_fade_deg > 0"
	if detail_share < 0.0 or detail_share > 0.1:
		return "detail_share must be in [0, 0.1]"
	if mesh_margin_m < 0.0 or lake_margin_m < 0.0 or slope_probe_m <= 0.0:
		return "margins and the slope probe must be positive"
	if ground_tol_m < 0.0 or ground_tol_per_px_m < 0.0:
		return "ground tolerances must not be negative"
	if smooth_step_m <= 0.0 or smooth_max < 1:
		return "smoothing numbers must be positive"
	return ""
