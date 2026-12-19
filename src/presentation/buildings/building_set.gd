class_name BuildingSet
extends RefCounted
## The buildings of one battle as the chunk layers read them (TASK-195a, BuildingField): the cut's
## BuildingGeometry (metres in the grid frame) plus, per building, what every LOD and the far
## shadow need without building its mass – centroid and anchor (world units), hand-over phase,
## footprint area, the minimum-area box (metres) and the estimated heights of its top and of its
## silhouette – and the tile index: each building in exactly one LOD0 tile and one silhouette tile,
## by its centroid; the direction of its street (TASK-196b, BuildingStreets). Made once per battle
## (`make`, on a worker behind the loading screen); read-only
## afterwards, so the planning threads share it.

## Building index ranges of one `make` job.
const JOBS := 16

var geometry: BuildingGeometry
## World units of one metre (1 / MapScale.metres_per_unit when made).
var units_per_m := 1.0
## Corner of tile (0, 0) (world units; the terrain lattice origin, so tiles align with the
## terrain_near chunks).
var origin := Vector2.ZERO
## Centroid of the outer ring (world units) and the anchor the shaders judge the building by: the
## centroid kept 0.01 units inside its LOD0 tile, so float32 never puts it in another tile.
var centroid := PackedVector2Array()
var anchor := PackedVector2Array()
var phase := PackedFloat32Array()
var area_m2 := PackedFloat32Array()
## Minimum-area box of the footprint (metres): centre, unit axis along its long side, half sizes
## (along, across). A round point structure: its circle's square.
var box_centre := PackedVector2Array()
var box_axis := PackedVector2Array()
var box_half := PackedVector2Array()
## Estimated height above the base (metres) of the roof top and of the silhouette's flat top.
var top_m := PackedFloat32Array()
var mean_m := PackedFloat32Array()
## Unit vector (metres frame) from the box centre to the nearest road within
## BuildingStreets.REACH_M, ZERO without one (the facade's door side, TASK-196b).
var street_dir := PackedVector2Array()
## 1 where the building is drawn at all (a buildable footprint or a round structure).
var drawable := PackedByteArray()
## Per LOD (0, 1, 2; BuildingLod.tile_units): Vector2i tile -> PackedInt32Array of building
## indices (ascending).
var index: Array[Dictionary] = [{}, {}, {}]
var _streets: BuildingStreets


## The set of `buildings` (null or empty: no buildings) with tiles from `tile_origin`; `threads`
## plans the boxes on the WorkerThreadPool; `roads` (the grid's RoadGeometry, null: none) give the
## street directions.
static func make(
	buildings: BuildingGeometry, tile_origin: Vector2, threads := true, roads: RoadGeometry = null
) -> BuildingSet:
	var result := BuildingSet.new()
	result.origin = tile_origin
	result.units_per_m = 1.0 / MapScale.metres_per_unit
	result.geometry = buildings if buildings != null else BuildingGeometry.new()
	var count := result.geometry.count()
	if count == 0:
		return result
	result.geometry.anchor(0)  # decodes and indexes before the threads read it
	result._streets = BuildingStreets.make(roads)
	var parts: Array = []
	parts.resize(JOBS)
	var job := func(k: int) -> void:
		@warning_ignore("integer_division")
		parts[k] = result._describe(count * k / JOBS, count * (k + 1) / JOBS)
	if threads:
		var task := WorkerThreadPool.add_group_task(
			LoadJobs.wrap_group(job, JOBS, "Building boxes"), JOBS, -1, true, "Building boxes"
		)
		WorkerThreadPool.wait_for_group_task_completion(task)
	else:
		for k in JOBS:
			job.call(k)
	result._join(parts)
	result._streets = null
	for lod in 3:
		var lists := {}
		for i in count:
			if result.drawable[i] != 0:
				_add(lists, result.tile_of(i, lod), i)
		for key: Vector2i in lists:
			result.index[lod][key] = PackedInt32Array(lists[key])
	return result


## Takes the parts of the `make` jobs in order (members are filled here: appending to another
## object's packed array from outside would append to a copy).
func _join(parts: Array) -> void:
	for part: Dictionary in parts:
		centroid.append_array(part["centroid"])
		anchor.append_array(part["anchor"])
		phase.append_array(part["phase"])
		area_m2.append_array(part["area"])
		box_centre.append_array(part["box_centre"])
		box_axis.append_array(part["box_axis"])
		box_half.append_array(part["box_half"])
		top_m.append_array(part["top"])
		mean_m.append_array(part["mean"])
		drawable.append_array(part["drawable"])
		street_dir.append_array(part["street"])


static func _add(index: Dictionary, key: Vector2i, i: int) -> void:
	if not index.has(key):
		index[key] = []
	(index[key] as Array).append(i)


func count() -> int:
	return centroid.size()


## Whether any building is drawn.
func is_empty() -> bool:
	return index[0].is_empty()


## The tile of LOD `lod` building `i` is in (by its centroid).
func tile_of(i: int, lod := 0) -> Vector2i:
	return tile_at(centroid[i], lod)


func tile_at(p: Vector2, lod := 0) -> Vector2i:
	return Vector2i(((p - origin) / BuildingLod.tile_units(lod)).floor())


## World rectangle of tile `tile` of LOD `lod`.
func tile_rect(tile: Vector2i, lod := 0) -> Rect2:
	var size := BuildingLod.tile_units(lod)
	return Rect2(origin + Vector2(tile) * size, Vector2.ONE * size)


## Buildings of tile `tile` of LOD `lod` (ascending indices).
func in_tile(tile: Vector2i, lod := 0) -> PackedInt32Array:
	return index[lod].get(tile, PackedInt32Array())


## The footprint points (metres) the ground fit reads: the cleaned outer ring, or a round
## structure's circle (8 points).
func footprint_points(i: int) -> PackedVector2Array:
	if geometry.is_point(i) or BuildingExtras.round_kind(int(geometry.types[i])) != "":
		var points := PackedVector2Array()
		var r := box_half[i].x
		for k in 8:
			points.append(box_centre[i] + Vector2.from_angle(k * TAU / 8.0) * r)
		return points
	return BuildingFootprint.clean(geometry.outer_ring(i))


## The four corners (metres) of building `i`'s box grown by `grow` metres, counter-clockwise.
func box_corners(i: int, grow := 0.0) -> PackedVector2Array:
	var a := box_axis[i]
	var across := Vector2(-a.y, a.x)
	var h := box_half[i] + Vector2(grow, grow)
	var c := box_centre[i]
	return PackedVector2Array(
		[
			c - a * h.x - across * h.y,
			c + a * h.x - across * h.y,
			c + a * h.x + across * h.y,
			c - a * h.x + across * h.y
		]
	)


## The per-building values of indices [from, to) (one `make` job).
func _describe(from: int, to: int) -> Dictionary:
	# Locals, not the Dictionary's arrays: appending through out["x"] would append to a copy.
	var centroids := PackedVector2Array()
	var anchors := PackedVector2Array()
	var phases := PackedFloat32Array()
	var areas := PackedFloat32Array()
	var centres := PackedVector2Array()
	var axes := PackedVector2Array()
	var halves := PackedVector2Array()
	var tops := PackedFloat32Array()
	var means := PackedFloat32Array()
	var drawables := PackedByteArray()
	var streets := PackedVector2Array()
	var defaults := BuildingDefaults.shipped()
	var tags := BuildingTags.shipped()
	for i in range(from, to):
		var b := _box_of(i, defaults, tags)
		var c: Vector2 = b["centroid"]
		var world := c * units_per_m
		var rect := tile_rect(tile_at(world)).grow(-0.01)
		centroids.append(world)
		anchors.append(world.clamp(rect.position, rect.end))
		phases.append(BuildingLod.phase(geometry.ids[i]))
		areas.append(b["area"])
		centres.append(b["centre"])
		axes.append(b["axis"])
		halves.append(b["half"])
		tops.append(b["top"])
		means.append(b["mean"])
		drawables.append(1 if b["drawable"] else 0)
		streets.append(_streets.direction(b["centre"]))
	return {
		"centroid": centroids,
		"anchor": anchors,
		"phase": phases,
		"area": areas,
		"box_centre": centres,
		"box_axis": axes,
		"box_half": halves,
		"top": tops,
		"mean": means,
		"drawable": drawables,
		"street": streets,
	}


## Box, area and height estimates of building `i` (metres).
func _box_of(i: int, defaults: BuildingDefaults, tags: BuildingTags) -> Dictionary:
	var result := {
		"centroid": geometry.anchor(i),
		"area": 0.0,
		"centre": geometry.anchor(i),
		"axis": Vector2.RIGHT,
		"half": Vector2.ZERO,
		"top": 0.0,
		"mean": 0.0,
		"drawable": false,
	}
	var type_id := int(geometry.types[i])
	var kind := BuildingExtras.round_kind(type_id)
	var height_m := geometry.heights_dm[i] / 10.0
	if geometry.is_point(i):
		if kind == "":
			return result
		var r := BuildingExtras.SILO_RADIUS_M if kind == "silo" else BuildingExtras.TOWER_RADIUS_M
		if kind == "chimney":
			r = BuildingExtras.STACK_RADIUS_M
		elif kind == "water_tower":
			r = BuildingExtras.TOWER_RADIUS_M * BuildingExtras.WATER_TANK_SCALE
		result["half"] = Vector2(r, r)
		result["area"] = PI * r * r
		var top := _round_height(kind, height_m)
		result["top"] = top
		result["mean"] = top
		result["drawable"] = true
		return result
	var outer := BuildingFootprint.clean(geometry.outer_ring(i))
	if outer.size() < 3:
		return result
	var area := BuildingFootprint.area(outer)
	var rect := BuildingFootprint.min_rect(outer)
	if rect == null or area < BuildingMass.MIN_AREA_M2:
		return result
	rect = rect.long_axis()
	var sum := Vector2.ZERO
	for p in outer:
		sum += p
	result["centroid"] = sum / outer.size()
	result["area"] = area
	result["centre"] = rect.centre
	result["axis"] = rect.axis
	result["half"] = rect.half
	result["drawable"] = true
	if kind != "":
		var top := _round_height(kind, height_m)
		result["top"] = top
		result["mean"] = top
		return result
	var cls := defaults.class_of_type(type_id)
	if cls < 0:
		cls = defaults.classify(area, rect.half.x / maxf(rect.half.y, 0.01), 2.0 * rect.half.y)
	var shape := BuildingTags.name_in(tags.roof_shapes, int(geometry.roof_shapes[i]))
	var pitched := defaults.pitch_max_deg[cls] > 0.0 and shape != "flat"
	var rise := 0.0
	if pitched:
		var pitch := 0.5 * (defaults.pitch_min_deg[cls] + defaults.pitch_max_deg[cls])
		rise = rect.half.y * tan(deg_to_rad(pitch))
	var eaves := 0.0
	if height_m > 0.0:
		eaves = maxf(height_m - rise, defaults.min_eaves_m)
	else:
		eaves = defaults.eaves_height(cls, int(geometry.levels[i]), area)
	result["top"] = eaves + rise
	result["mean"] = eaves + 0.5 * rise
	return result


static func _round_height(kind: String, height_m: float) -> float:
	if height_m > 0.0:
		return height_m
	match kind:
		"silo":
			return 0.5 * (BuildingExtras.SILO_MIN_H_M + BuildingExtras.SILO_MAX_H_M)
		"chimney":
			return BuildingExtras.STACK_HEIGHT_M
		"water_tower":
			return BuildingExtras.WATER_TOWER_HEIGHT_M + BuildingExtras.WATER_TANK_HEIGHT_M
	return BuildingExtras.TOWER_HEIGHT_M
