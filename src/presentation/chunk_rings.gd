class_name ChunkRings
extends Resource
## Distance rings of the chunked world (TASK-072b, ChunkManager): per chunk layer the draw reach in
## metres around the camera target. A layer's chunks are built within `build_factor` x its reach
## and freed beyond `free_factor` x the build radius (hysteresis: a camera wobbling around the
## build border builds and frees nothing). LOW quality multiplies every reach by
## `low_quality_factor`. Presentation data kept as data/visuals/chunk_rings.tres; metres become
## world units through MapScale, so the rings stay right at any map scale.

const PATH := "res://data/visuals/chunk_rings.tres"
## start_reach_m values besides metres: the whole build ring / the start view within the draw reach.
const FULL := &"full"
const VIEW := &"view"

## Layer id (StringName) -> draw reach in metres, measured from the camera target (XZ).
@export var reach_m: Dictionary = {}
## Build ring = reach x build_factor.
@export var build_factor := 1.5
## Free ring = build ring x free_factor.
@export var free_factor := 1.2
## LOW quality: every reach x this.
@export var low_quality_factor := 0.66
## The start rule of every chunk layer (TASK-275b, TASK-275m): what is built behind the loading
## screen. Layer id -> metres (the chunks touching the start view within min(draw reach, metres)
## + start_margin_m), VIEW (the start view within the draw reach + start_margin_m) or FULL (the
## whole build ring, as in play). Every registered layer has a row (tested); the rest of a limited
## layer's ring is built in play after the first frame.
@export var start_reach_m: Dictionary = {}
## Metres added to a limited layer's start radius: a first zoom out never shows empty ground.
@export var start_margin_m := 300.0


## The rings of data/visuals/chunk_rings.tres.
static func load_default() -> ChunkRings:
	return load(PATH) as ChunkRings


## Draw reach of `layer` in world units (0 for an unknown layer: it builds nothing).
func reach(layer: StringName, low_quality := false) -> float:
	var metres: float = reach_m.get(layer, 0.0)
	return MapScale.to_units(metres) * (low_quality_factor if low_quality else 1.0)


## Whether `layer` has a start rule row (metres, VIEW or FULL).
func has_start_rule(layer: StringName) -> bool:
	return start_reach_m.has(layer)


## Whether `layer` builds only its start view behind the loading screen (a metres or VIEW row).
func start_limited(layer: StringName) -> bool:
	var rule: Variant = start_reach_m.get(layer, FULL)
	return not (rule is StringName or rule is String) or StringName(rule) != FULL


## The loading-screen radius of `layer` in world units around the camera target: min(
## `draw_reach` (world units), the row's metres) + start_margin_m; 0 for a FULL layer or one
## without a row (no limit).
func start_radius(layer: StringName, draw_reach: float) -> float:
	if not start_limited(layer):
		return 0.0
	var rule: Variant = start_reach_m[layer]
	var limit := draw_reach
	if rule is float or rule is int:
		limit = minf(draw_reach, MapScale.to_units(float(rule)))
	return limit + start_margin()


## start_margin_m in world units.
func start_margin() -> float:
	return MapScale.to_units(start_margin_m)


## Chunks of `layer` whose nearest point lies within this distance (world units) of the camera
## target are built.
func build_radius(layer: StringName, low_quality := false) -> float:
	return reach(layer, low_quality) * build_factor


## Built chunks of `layer` farther than this from the camera target are freed.
func free_radius(layer: StringName, low_quality := false) -> float:
	return build_radius(layer, low_quality) * free_factor
