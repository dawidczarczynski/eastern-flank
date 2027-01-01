class_name TerrainNearLods
extends RefCounted
## Coarser index lists of a near terrain chunk (TASK-328), drawn by Godot's own mesh LOD: every
## STRIDES-th vertex inside, every vertex along the chunk's border, so neighbouring chunks meet
## without a gap whatever level each draws. The ground shader is the dearest of the frame and the
## card shades the pixels along every triangle edge twice: at 4.5 m triangles that cost up to
## 1.1 ms. A level is named by its error - how far the ground it leaves out lies from it - and
## Godot takes it where that error is smaller than a pixel.

const STRIDES: Array[int] = [2, 4, 8]
## No level is taken from nearer than this error would allow (world units; flat ground has none).
const LEAST_ERROR := 1e-5

## Stride -> the index list of the surface.
static var _indices: Dictionary = _all_indices()


## {error: indices} for ArrayMesh.add_surface_from_arrays, smallest error first; `vertices` the
## (CELLS + 1)^2 surface vertices first, `skirt` the indices drawn at every level. Any thread.
static func levels(vertices: PackedVector3Array, skirt: PackedInt32Array) -> Dictionary:
	var out := {}
	var least := LEAST_ERROR
	for stride in STRIDES:
		least = maxf(error_of(vertices, stride), least * 1.01)
		var indices: PackedInt32Array = _indices[stride].duplicate()
		indices.append_array(skirt)
		out[least] = indices
	return out


## The largest height (world units) between a vertex and the coarse triangle under it.
static func error_of(vertices: PackedVector3Array, stride: int) -> float:
	var n := TerrainNear.CELLS
	var row := n + 1
	var worst := 0.0
	for j in range(0, n, stride):
		for i in range(0, n, stride):
			var at := j * row + i
			var ya := vertices[at].y
			var yb := vertices[at + stride].y
			var yc := vertices[at + stride * row].y
			var yd := vertices[at + stride * row + stride].y
			for b in stride + 1:
				for a in stride + 1:
					var u := float(a) / stride
					var v := float(b) / stride
					var y := ya + u * (yb - ya) + v * (yc - ya)
					if u + v > 1.0:
						y = yd + (1.0 - u) * (yc - yd) + (1.0 - v) * (yb - yd)
					worst = maxf(worst, absf(vertices[at + b * row + a].y - y))
	return worst


static func _all_indices() -> Dictionary:
	var out := {}
	for stride in STRIDES:
		out[stride] = surface_indices(stride)
	return out


## The surface's triangles: a grid of `stride` cells inside, and along each side a strip between it
## and every vertex of the border.
static func surface_indices(stride: int) -> PackedInt32Array:
	var n := TerrainNear.CELLS
	var out := PackedInt32Array()
	for b in range(stride, n - stride, stride):
		for a in range(stride, n - stride, stride):
			var p := Vector2i(a, b)
			var q := p + Vector2i(stride, stride)
			_triangle(out, p, Vector2i(q.x, p.y), Vector2i(p.x, q.y))
			_triangle(out, Vector2i(q.x, p.y), q, Vector2i(p.x, q.y))
	# Per side: a border point and the inner line's point at `s` metres along it.
	var sides: Array[Callable] = [
		func(s: int, d: int) -> Vector2i: return Vector2i(s, d),
		func(s: int, d: int) -> Vector2i: return Vector2i(s, n - d),
		func(s: int, d: int) -> Vector2i: return Vector2i(d, s),
		func(s: int, d: int) -> Vector2i: return Vector2i(n - d, s),
	]
	for at in sides:
		var outer := 0
		var inner := stride
		while outer < n or inner < n - stride:
			var step_outer := outer < n
			if step_outer and inner < n - stride:
				step_outer = outer + 0.5 <= inner + stride * 0.5
			var next := outer + 1 if step_outer else inner + stride
			_triangle(
				out,
				at.call(outer, 0),
				at.call(inner, stride),
				at.call(next, 0 if step_outer else stride)
			)
			if step_outer:
				outer = next
			else:
				inner = next
	return out


## Appends the triangle, clockwise seen from above (TerrainChunks.grid_indices).
static func _triangle(out: PackedInt32Array, a: Vector2i, b: Vector2i, c: Vector2i) -> void:
	var row := TerrainNear.CELLS + 1
	var turns := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
	var second := b if turns > 0 else c
	var third := c if turns > 0 else b
	out.append_array([a.y * row + a.x, second.y * row + second.x, third.y * row + third.x])
