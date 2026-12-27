class_name OverlayGeometry
extends RefCounted
## Pure geometry for map overlays (reach wash, rings, path dots, hover pulse).
## Port of patchGeo / ringGeo / the path curve in docs/design/v1/game_screen.scene.js.
## Hexes are pointy-top with corners at 60°·i − 30°, like Hex.to_world.

const _SAMPLES_PER_SEGMENT := 32
const MAX_DOTS_POINTS := 80
const SKIPPED_POINTS := 2
const GRID_ALPHA_NEAR := 0.16
const GRID_ALPHA_FAR := 0.05
const GRID_SELECTED_FACTOR := 1.5
## Points per worker task of drape_threaded.
const DRAPE_BLOCK := 16384
## Closer than this (world units) the unit ring's band no longer widens with the zoom.
const RING_THIN_DISTANCE := 3.0
## Steps of the thinned band's width (the ring is rebuilt when the step changes).
const RING_THIN_STEPS := 8
## Narrowest ring band on screen (px).
const RING_MIN_PIXELS := 2.0


static func _corner_dir(i: int) -> Vector2:
	var a := deg_to_rad(60.0 * i - 30.0)
	return Vector2(cos(a), sin(a))


## Filled hexagon as a triangle list in XZ: 6 sectors, each subdivided n×n.
static func hex_patch(center: Vector2, scale: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for s in 6:
		var b := _corner_dir(s) * scale
		var c := _corner_dir(s + 1) * scale
		for i in n:
			for j in n - i:
				out.append(center + (b * i + c * j) / n)
				out.append(center + (b * (i + 1) + c * j) / n)
				out.append(center + (b * i + c * (j + 1)) / n)
				if j < n - i - 1:
					out.append(center + (b * (i + 1) + c * j) / n)
					out.append(center + (b * (i + 1) + c * (j + 1)) / n)
					out.append(center + (b * i + c * (j + 1)) / n)
	return out


## Share (0..1, in steps of 1 / RING_THIN_STEPS) of its width that a ring band of `band` world
## units keeps for a camera `distance` units away (vertical field of view `fov_degrees`, viewport
## `viewport_height` px): 1 from RING_THIN_DISTANCE on, closer it shrinks with the distance so the
## band keeps the screen width it has at 3 units instead of ballooning, never below 2 px.
## Rings stay hex-sized (TASK-137); only their band thins.
static func ring_band_scale(
	distance: float, fov_degrees: float, viewport_height: float, band: float
) -> float:
	if distance >= RING_THIN_DISTANCE or distance <= 0.0 or fov_degrees <= 0.0 or band <= 0.0:
		return 1.0
	if viewport_height <= 0.0:
		return 1.0
	var pixels_per_unit := viewport_height / (2.0 * distance * tan(deg_to_rad(fov_degrees) * 0.5))
	var floor_share := RING_MIN_PIXELS / (band * pixels_per_unit)
	var share := maxf(distance / RING_THIN_DISTANCE, floor_share)
	var step := ceilf(minf(share, 1.0) * RING_THIN_STEPS) / RING_THIN_STEPS
	return maxf(step, 1.0 / RING_THIN_STEPS)


## Hexagonal ring between radii r0 and r1 as a triangle list in XZ.
static func hex_ring(center: Vector2, r0: float, r1: float, segments: int) -> PackedVector2Array:
	var total := 6 * segments
	var dirs := PackedVector2Array()
	for k in total:
		var s := k / segments
		var t := float(k % segments) / segments
		dirs.append(_corner_dir(s).lerp(_corner_dir(s + 1), t))
	var out := PackedVector2Array()
	for k in total:
		var d0 := dirs[k]
		var d1 := dirs[(k + 1) % total]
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


## The mesh of the `triangles` (x, z) `lift` above `ground_height`, or above the level `y` without a
## valid one. Neighbouring triangles share corners: every height is asked once.
static func draped_mesh(
	triangles: PackedVector2Array, ground_height: Callable, lift: float, y: float
) -> ArrayMesh:
	var known := {}
	var out := PackedVector3Array()
	for p in triangles:
		if not known.has(p):
			known[p] = float(ground_height.call(p.x, p.y)) if ground_height.is_valid() else y
		out.append(Vector3(p.x, float(known[p]) + lift, p.y))
	return triangles_mesh(out)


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


## Uniform Catmull-Rom through `centers` (end points duplicated), resampled to count + 1
## points at equal arc length.
static func curve_points(centers: PackedVector2Array, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if centers.is_empty():
		return out
	if centers.size() == 1 or count <= 0:
		out.append(centers[0])
		return out
	var dense := PackedVector2Array()
	var last := centers.size() - 1
	for seg in last:
		var p0 := centers[maxi(seg - 1, 0)]
		var p1 := centers[seg]
		var p2 := centers[seg + 1]
		var p3 := centers[mini(seg + 2, last)]
		for k in _SAMPLES_PER_SEGMENT:
			var t := float(k) / _SAMPLES_PER_SEGMENT
			dense.append(_catmull_rom(p0, p1, p2, p3, t))
	dense.append(centers[last])
	var lengths := PackedFloat64Array([0.0])
	for i in range(1, dense.size()):
		lengths.append(lengths[i - 1] + dense[i].distance_to(dense[i - 1]))
	var total := lengths[lengths.size() - 1]
	var idx := 1
	for k in count + 1:
		var target := total * k / count
		while idx < dense.size() - 1 and lengths[idx] < target:
			idx += 1
		var span := lengths[idx] - lengths[idx - 1]
		var f := 0.0 if span <= 0.0 else clampf((target - lengths[idx - 1]) / span, 0.0, 1.0)
		out.append(dense[idx - 1].lerp(dense[idx], f))
	return out


static func _catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return (
		0.5
		* (
			2.0 * p1
			+ (p2 - p0) * t
			+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
			+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3
		)
	)


## Number of dots drawn for a path of `tiles` tiles (unit tile included).
static func path_dot_count(tiles: int) -> int:
	return maxi(0, mini(MAX_DOTS_POINTS, (tiles - 1) * 5) - 1)


## Hover ring opacity: 0.6 + 0.25·sin(t / 260 ms).
static func hover_alpha(time_ms: float) -> float:
	return 0.6 + 0.25 * sin(time_ms / 260.0)


## Hex grid line opacity (TASK-049): fades linearly from GRID_ALPHA_NEAR at the close range
## (CameraMath.CLOSE_RANGE_DISTANCE and closer) to GRID_ALPHA_FAR at the farthest zoom, stronger
## while a unit is selected (hex counting matters then).
static func grid_alpha(distance: float, selected: bool) -> float:
	var near := CameraMath.CLOSE_RANGE_DISTANCE
	var t := clampf((distance - near) / (CameraMath.MAX_DISTANCE - near), 0.0, 1.0)
	var alpha := lerpf(GRID_ALPHA_NEAR, GRID_ALPHA_FAR, t)
	return alpha * GRID_SELECTED_FACTOR if selected else alpha


## Outer boundary of a set of hex tiles: every tile edge whose neighbour is not in `coords`,
## as consecutive point pairs (a0, b0, a1, b1, ...) in XZ. `size` is the hex corner distance.
static func boundary_edges(coords: Array[Vector2i], size: float) -> PackedVector2Array:
	var members := {}
	for c in coords:
		members[c] = true
	var out := PackedVector2Array()
	for c in coords:
		var w := Hex.to_world(c, size)
		var center := Vector2(w.x, w.z)
		for d in Hex.DIRECTIONS:
			if members.has(c + d):
				continue
			var edge := _edge_towards(d)
			out.append(center + _corner_dir(edge) * size)
			out.append(center + _corner_dir(edge + 1) * size)
	return out


## Index i of the edge (between corner i and i + 1) facing the neighbour in direction `d`.
## Edge i faces the angle 60°·i.
static func _edge_towards(d: Vector2i) -> int:
	var w := Hex.to_world(d, 1.0)
	return posmod(roundi(rad_to_deg(atan2(w.z, w.x)) / 60.0), 6)


## Thin ribbon (triangle list in XZ) along each edge pair from boundary_edges(), `width` wide,
## each edge split into `subdivisions` pieces so the draped ribbon follows the terrain. Pieces
## overlap by half a width so corners stay closed.
static func edge_ribbons(
	edges: PackedVector2Array, width: float, subdivisions: int
) -> PackedVector2Array:
	var out := PackedVector2Array()
	var half := width / 2.0
	for e in edges.size() / 2:
		var a := edges[e * 2]
		var b := edges[e * 2 + 1]
		var dir := (b - a).normalized()
		var normal := Vector2(-dir.y, dir.x) * half
		for s in subdivisions:
			var p0 := a.lerp(b, float(s) / subdivisions)
			var p1 := a.lerp(b, float(s + 1) / subdivisions)
			if s == 0:
				p0 -= dir * half
			if s == subdivisions - 1:
				p1 += dir * half
			out.append_array([p0 - normal, p1 - normal, p0 + normal])
			out.append_array([p0 + normal, p1 - normal, p1 + normal])
	return out


## The line points (pairs) of the outlines of `grid`'s tiles whose centre lies in `rect` (world
## x, z), each edge in `segments` pieces draped on `height`(x, z) + `lift`; water tiles have none
## (their shore edges are drawn by the land side). Pure: MapView plans grid chunks on worker
## threads with it.
static func grid_outline_points(
	grid: HexGrid, hex_size: float, rect: Rect2, segments: int, lift: float, height: Callable
) -> PackedVector3Array:
	var corners: Array[Vector2] = []
	for s in 7:
		var angle := deg_to_rad(60.0 * s - 30.0)
		corners.append(Vector2(cos(angle), sin(angle)) * hex_size)
	var points := PackedVector3Array()
	for c in ScatterPlanner.coords_near(grid, rect):
		var center := Hex.to_world(c, hex_size)
		if not ScatterPlanner.in_rect(center, rect):
			continue  # on the rect's end edge: the next chunk draws it
		if grid.get_terrain(c) == Terrain.Type.WATER:
			continue
		for s in 6:
			for k in segments:
				for t: float in [float(k) / segments, float(k + 1) / segments]:
					var p := corners[s].lerp(corners[s + 1], t)
					var x := center.x + p.x
					var z := center.z + p.y
					points.append(Vector3(x, float(height.call(x, z)) + lift, z))
	return points


## A mesh of the triangle list `vertices`.
static func triangles_mesh(vertices: PackedVector3Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
