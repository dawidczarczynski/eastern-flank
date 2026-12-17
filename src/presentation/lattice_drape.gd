class_name LatticeDrape
extends RefCounted
## Drapes many points onto a height function sampled on a regular lattice (TASK-266): every point
## takes the height of the lattice triangle under it, the triangles split as the near terrain mesh
## (TerrainNear, TerrainChunks.grid_indices: corners a = (i, j), b = (i + 1, j), c = (i, j + 1),
## d = (i + 1, j + 1); u + v <= 1 is triangle a b c, else d c b). With the near mesh's lattice
## (origin = the terrain lattice origin, step = TerrainNear.STEP) and the exact ground, a draped
## road ribbon follows the near mesh's lattice and triangle split over the exact ground (not the
## drawn heights where those are carved at rivers or flattened).
##
## The height function is called once per lattice vertex that a point needs, not once per point:
## the road ribbons of a town cut have ~3 M points but touch only ~0.5 M near-mesh vertices, and
## the exact ground is a GDScript query of ~25 us. With `threads` every pass runs on the
## WorkerThreadPool (the height function must be safe to call from several threads at once, like
## TerrainSurface.ground_height after `prime`); the result is the same with or without threads.

## Points per worker job.
const BLOCK := 32768
## Lattice keys: (i + KEY_OFFSET) * KEY_ROW + (j + KEY_OFFSET), i and j in lattice steps.
const KEY_OFFSET := 1 << 20
const KEY_ROW := 1 << 22


## `points` (world XZ) draped onto `height` (Callable(x: float, z: float) -> float) sampled on the
## lattice `origin` + (i, j) * `step`, plus `lift`: Vector3(x, height + lift, z) per point.
static func drape(
	points: PackedVector2Array,
	height: Callable,
	origin: Vector2,
	step: float,
	lift: float,
	threads := true
) -> PackedVector3Array:
	var inv := 1.0 / step
	# 1. The lattice cells under the points.
	var cells := _merged(
		WorkerBlocks.run(
			ceili(points.size() / float(BLOCK)),
			func(b: int) -> Dictionary: return _cells_of(points, b, origin, inv),
			threads
		)
	)
	var cell_keys: Array = cells.keys()
	var cell_blocks := ceili(cell_keys.size() / float(BLOCK))
	# 2. Their corners, each vertex once.
	var vertices := _merged(
		WorkerBlocks.run(
			cell_blocks, func(b: int) -> Dictionary: return _corners_of(cell_keys, b), threads
		)
	)
	var vertex_keys: Array = vertices.keys()
	# 3. The height function at each vertex.
	var heights := _merged(
		WorkerBlocks.run(
			ceili(vertex_keys.size() / float(BLOCK)),
			func(b: int) -> Dictionary: return _heights_of(vertex_keys, b, height, origin, step),
			threads
		)
	)
	# 4. Per cell its four corner heights.
	var corners := _merged(
		WorkerBlocks.run(
			cell_blocks,
			func(b: int) -> Dictionary: return _cell_heights(cell_keys, b, heights),
			threads
		)
	)
	# 5. Every point on its triangle.
	var parts := WorkerBlocks.run(
		ceili(points.size() / float(BLOCK)),
		func(b: int) -> PackedVector3Array: return _draped(points, b, corners, origin, inv, lift),
		threads
	)
	var out := PackedVector3Array()
	for part: PackedVector3Array in parts:
		out.append_array(part)
	return out


## Height at `p` of the lattice triangle under it, the corners from `height` (the single-point
## reference of `drape`, for tests).
static func height_at(p: Vector2, height: Callable, origin: Vector2, step: float) -> float:
	var f := (p - origin) * (1.0 / step)
	var i := floori(f.x)
	var j := floori(f.y)
	var u := f.x - i
	var v := f.y - j
	var x := origin.x + i * step
	var z := origin.y + j * step
	var ha: float = height.call(x, z)
	var hb: float = height.call(origin.x + (i + 1) * step, z)
	var hc: float = height.call(x, origin.y + (j + 1) * step)
	if u + v <= 1.0:
		return ha + u * (hb - ha) + v * (hc - ha)
	var hd: float = height.call(origin.x + (i + 1) * step, origin.y + (j + 1) * step)
	return hd + (1.0 - u) * (hc - hd) + (1.0 - v) * (hb - hd)


## The number of lattice vertices `drape` samples for `points` (statistics, tests).
static func vertex_count(points: PackedVector2Array, origin: Vector2, step: float) -> int:
	var cells := _cells_of(points, -1, origin, 1.0 / step)
	return _corners_of(cells.keys(), -1).size()


static func _merged(parts: Array) -> Dictionary:
	if parts.is_empty():
		return {}
	var out: Dictionary = parts[0]
	for k in range(1, parts.size()):
		out.merge(parts[k])
	return out


## Block `b` of `keys` (-1: all) as [from, to).
static func _range(size: int, b: int) -> Vector2i:
	if b < 0:
		return Vector2i(0, size)
	return Vector2i(b * BLOCK, mini(size, (b + 1) * BLOCK))


static func _cells_of(
	points: PackedVector2Array, b: int, origin: Vector2, inv: float
) -> Dictionary:
	var cells := {}
	var r := _range(points.size(), b)
	for k in range(r.x, r.y):
		var f := (points[k] - origin) * inv
		cells[(floori(f.x) + KEY_OFFSET) * KEY_ROW + floori(f.y) + KEY_OFFSET] = true
	return cells


static func _corners_of(cell_keys: Array, b: int) -> Dictionary:
	var out := {}
	var r := _range(cell_keys.size(), b)
	for k in range(r.x, r.y):
		var key: int = cell_keys[k]
		out[key] = true
		out[key + 1] = true
		out[key + KEY_ROW] = true
		out[key + KEY_ROW + 1] = true
	return out


static func _heights_of(
	vertex_keys: Array, b: int, height: Callable, origin: Vector2, step: float
) -> Dictionary:
	var out := {}
	var r := _range(vertex_keys.size(), b)
	for k in range(r.x, r.y):
		var key: int = vertex_keys[k]
		@warning_ignore("integer_division")
		var i := key / KEY_ROW - KEY_OFFSET
		var j := key % KEY_ROW - KEY_OFFSET
		out[key] = height.call(origin.x + i * step, origin.y + j * step)
	return out


static func _cell_heights(cell_keys: Array, b: int, heights: Dictionary) -> Dictionary:
	var out := {}
	var r := _range(cell_keys.size(), b)
	for k in range(r.x, r.y):
		var key: int = cell_keys[k]
		out[key] = Vector4(
			heights[key], heights[key + KEY_ROW], heights[key + 1], heights[key + KEY_ROW + 1]
		)
	return out


static func _draped(
	points: PackedVector2Array,
	b: int,
	corners: Dictionary,
	origin: Vector2,
	inv: float,
	lift: float
) -> PackedVector3Array:
	var r := _range(points.size(), b)
	var out := PackedVector3Array()
	out.resize(r.y - r.x)
	for k in range(r.x, r.y):
		var p := points[k]
		var f := (p - origin) * inv
		var i := floori(f.x)
		var j := floori(f.y)
		var u := f.x - i
		var v := f.y - j
		var h: Vector4 = corners[(i + KEY_OFFSET) * KEY_ROW + j + KEY_OFFSET]
		var y := (
			h.x + u * (h.y - h.x) + v * (h.z - h.x)
			if u + v <= 1.0
			else h.w + (1.0 - u) * (h.z - h.w) + (1.0 - v) * (h.y - h.w)
		)
		out[k - r.x] = Vector3(p.x, y + lift, p.y)
	return out
