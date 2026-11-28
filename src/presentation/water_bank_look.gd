class_name WaterBankLook
extends RefCounted
## Ground materials of the banks and beds of the real water (TASK-223e, ADR 0034 decision 4) as
## TerrainSplat weights, from the slope and the context of a ground point: exposed soil / clay on
## steep banks, the base cover (grass) on gentle ones, marshy ground (the reeds' bed) on flat banks
## of shallow water, sand only on a river's point bars (the inner side of a bend; beaches would need
## data that is not imported yet), mud under the water. Thresholds: WaterBankSettings
## (data/map/water_banks.tres). `probe` reads the WaterTerrain, `apply` is pure.

const _DEG := 180.0 / PI
## Marsh ground of a reedy bank: shares of mud and grass (as TerrainSplat.MARSH_MUD).
const _REED_MUD := 0.45
## Exposed soil: soil with a little dirt.
const _SOIL_SOIL := 0.75
const _SOIL_DIRT := 0.25
## Search radius for the nearest reach beside a bank point, metres.
const _REACH_RADIUS_M := 250.0


## What the water does at world (x, z): {shore (0..1 wet share), in_water, depth_m (below the
## surface, 0 on land), slope_deg, inner (a point bar side of a river bend)}; empty away from the
## water (shore 0).
static func probe(
	water: WaterTerrain, x: float, z: float, settings: WaterBankSettings
) -> Dictionary:
	var shore := water.shore_at(x, z)
	if shore <= 0.0:
		return {}
	var mpu := water.metres_per_unit
	var p := Vector2(x, z) * mpu
	var ground := water.height_m(p)
	var level := water.network.surface_at(p)
	var in_water := not is_nan(level)
	var d := settings.slope_probe_m
	var gx := (
		(water.height_m(p + Vector2(d, 0.0)) - water.height_m(p - Vector2(d, 0.0))) / (2.0 * d)
	)
	var gz := (
		(water.height_m(p + Vector2(0.0, d)) - water.height_m(p - Vector2(0.0, d))) / (2.0 * d)
	)
	var slope := atan(sqrt(gx * gx + gz * gz)) * _DEG
	var inner := false
	var near := water.network.nearest_reach(p, _REACH_RADIUS_M)
	if not near.is_empty():
		var reach := water.network.reaches[int(near["reach"])]
		var seg := int(near["segment"])
		var along := reach.points[seg + 1] - reach.points[seg]
		var left := Vector2(along.y, -along.x).dot(p - Vector2(near["point"])) > 0.0
		var cut := reach.cut_bank_left[seg] if left else reach.cut_bank_right[seg]
		inner = cut == 0
	return {
		"shore": shore,
		"in_water": in_water,
		"depth_m": maxf(level - ground, 0.0) if in_water else 0.0,
		"slope_deg": slope,
		"inner": inner,
	}


## `weights` (TerrainSplat, summing to 1) with the water's materials from `probe`
## (WaterBankLook.probe); unchanged for an empty probe.
static func apply(
	weights: PackedFloat32Array, probe: Dictionary, settings: WaterBankSettings
) -> PackedFloat32Array:
	if probe.is_empty():
		return weights
	var slope: float = probe["slope_deg"]
	var shore: float = probe["shore"]
	var flat := slope <= settings.reed_max_slope_deg
	if probe["in_water"]:
		var depth: float = probe["depth_m"]
		var reed := 0.0
		if flat:
			reed = (
				settings.reed_strength * (1.0 - smoothstep(0.0, settings.reed_max_depth_m, depth))
			)
		return _mixed(_bed(reed), weights, 1.0)
	var result := weights
	var soil := smoothstep(
		settings.soil_slope_deg - settings.soil_fade_deg, settings.soil_slope_deg, slope
	)
	if soil > 0.0:
		result = _mixed(_soil(), result, soil)
	elif flat:
		result = _mixed(_bed(settings.reed_strength), result, settings.reed_strength * shore)
	var wet := settings.wet_edge_mud * shore * shore * (1.0 - soil)
	if wet > 0.0:
		var mud := PackedFloat32Array()
		mud.resize(TerrainSplat.LAYER_COUNT)
		mud[TerrainSplat.MUD] = 1.0
		result = _mixed(mud, result, wet)
	if probe["inner"] and slope <= settings.sand_max_slope_deg:
		result = TerrainSplat.with_sand(result, settings.sand_strength * shore)
	return result


## Weights of the bed under the water: mud, with marsh grass in the shallows (`reed` 0..1).
static func _bed(reed: float) -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(TerrainSplat.LAYER_COUNT)
	w[TerrainSplat.MUD] = 1.0 - reed * (1.0 - _REED_MUD)
	w[TerrainSplat.GRASS] = reed * (1.0 - _REED_MUD)
	return w


static func _soil() -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(TerrainSplat.LAYER_COUNT)
	w[TerrainSplat.SOIL] = _SOIL_SOIL
	w[TerrainSplat.DIRT] = _SOIL_DIRT
	return w


## `a` * k + `b` * (1 - k), weights.
static func _mixed(a: PackedFloat32Array, b: PackedFloat32Array, k: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = lerpf(b[i], a[i], k)
	return out
