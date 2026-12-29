class_name OverlayGeometry
extends RefCounted
## Pure geometry of shapes draped over the ground: rings and the lift onto a height function.

## Points per worker task of drape_threaded.
const DRAPE_BLOCK := 16384


## Circular ring between radii r0 and r1 as a triangle list in XZ, `segments` pieces round.
static func circle_ring(center: Vector2, r0: float, r1: float, segments: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in segments:
		var d0 := Vector2.from_angle(TAU * k / segments)
		var d1 := Vector2.from_angle(TAU * (k + 1) / segments)
		var a := center + d0 * r0
		var b := center + d0 * r1
		var c := center + d1 * r0
		var d := center + d1 * r1
		out.append_array([a, c, b, b, c, d])
	return out


## Lifts XZ points onto the surface: y = ground_height + lift.
static func drape(
	points: PackedVector2Array, surface: TerrainSurface, lift: float
) -> PackedVector3Array:
	return drape_with(points, surface.ground_height, lift)


## Same as drape() with any height function (x: float, z: float) -> float, e.g. the cheaper
## height of the drawn terrain mesh.
static func drape_with(
	points: PackedVector2Array, height: Callable, lift: float
) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(points.size())
	for i in points.size():
		var p := points[i]
		out[i] = Vector3(p.x, float(height.call(p.x, p.y)) + lift, p.y)
	return out


## drape_with on worker threads, in blocks of DRAPE_BLOCK points: for the road ribbons of a cut
## (millions of points, one GDScript height query each). `height` must be safe to call from
## several threads at once (TerrainSurface.ground_height after `prime`). Same result, same order.
static func drape_threaded(
	points: PackedVector2Array, height: Callable, lift: float
) -> PackedVector3Array:
	var blocks := ceili(points.size() / float(DRAPE_BLOCK))
	if blocks <= 1:
		return drape_with(points, height, lift)
	var parts: Array[PackedVector3Array] = []
	parts.resize(blocks)
	var fill := func(b: int) -> void:
		var from := b * DRAPE_BLOCK
		parts[b] = drape_with(points.slice(from, from + DRAPE_BLOCK), height, lift)
	var id := WorkerThreadPool.add_group_task(
		LoadJobs.wrap_group(fill, blocks, "Drape"), blocks, -1, true, "Drape"
	)
	WorkerThreadPool.wait_for_group_task_completion(id)
	var out := PackedVector3Array()
	for part in parts:
		out.append_array(part)
	return out
