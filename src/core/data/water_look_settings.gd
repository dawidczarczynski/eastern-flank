class_name WaterLookSettings
extends Resource
## How the real water looks (TASK-223i, ADR 0034 decision 4): the colour per water type, the dark
## reflection of the forest along a shore and the flow speed of the ripples.
## data/map/water_look.tres.
## Look data, read by the presentation layer (WaterSurfaces, TerrainGround).

const PATH := "res://data/map/water_look.tres"

static var _shipped: WaterLookSettings

## Lowland rivers: dark olive / tea, kept dark enough to read against the green belts.
@export var river_shallow := Color(0.2, 0.29, 0.27)
@export var river_deep := Color(0.09, 0.16, 0.16)
## Lakes: dark blue-green.
@export var lake_shallow := Color(0.1, 0.3, 0.3)
@export var lake_deep := Color(0.05, 0.17, 0.2)
## Ponds (a still body of at most `pond_max_area_m2`): green.
@export var pond_shallow := Color(0.2, 0.36, 0.17)
@export var pond_deep := Color(0.1, 0.22, 0.12)
@export var pond_max_area_m2 := 15000.0
## Marsh round a mouth (WaterMouths, TASK-229): the ground colour it pulls the land towards and
## how far (0..1) at full marsh strength.
@export var marsh_color := Color(0.25, 0.26, 0.1)
@export var marsh_strength := 0.75
## Depth (metres, scene depth) at which a river is fully deep where the bed is resolved, and at
## which a lake is.
@export var river_deep_m := 1.2
@export var lake_deep_m := 1.0
## Bank reflection fake: trees of `tree_height_m` along a shore darken the sky reflection. The
## reflected strip reaches at most `reflect_reach` tree heights from the pixel (less when looking
## steeply down), `reflect_strength` is the share of the reflection replaced by `tree_color`.
@export var tree_height_m := 20.0
@export var reflect_reach := 2.5
@export var reflect_strength := 0.85
@export var tree_color := Color(0.02, 0.045, 0.03)
## A river mesh must match the ground shader's river paint (the albedo): its sky emission is scaled
## by `reach_sky_share` and its specular is `reach_specular` (a lake keeps the full sky look).
@export var reach_sky_share := 0.2
@export var reach_specular := 0.1
## Ripple speed (m/s) = Reach.current * `flow_gain`, kept between `flow_min` and `flow_max`
## (a calm reach still drifts a little, a torrent does not blur).
@export var flow_gain := 1.0
@export var flow_min := 0.12
@export var flow_max := 1.4


static func shipped() -> WaterLookSettings:
	if _shipped == null:
		_shipped = load(PATH) as WaterLookSettings
	return _shipped


## Ripple speed (m/s) of a reach vertex with the solved `current` (m/s).
func ripple_speed(current: float) -> float:
	return clampf(current * flow_gain, flow_min, flow_max)


## True when a still body of `area_m2` is drawn as a pond.
func is_pond(area_m2: float) -> bool:
	return area_m2 <= pond_max_area_m2


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if flow_min < 0.0 or flow_max < flow_min or flow_gain < 0.0:
		return "flow numbers must satisfy 0 <= flow_min <= flow_max, flow_gain >= 0"
	if tree_height_m <= 0.0 or reflect_reach <= 0.0:
		return "tree_height_m and reflect_reach must be positive"
	if reflect_strength < 0.0 or reflect_strength > 1.0:
		return "reflect_strength must be in [0, 1]"
	if river_deep_m <= 0.0 or lake_deep_m <= 0.0:
		return "deep_m values must be positive"
	return ""
