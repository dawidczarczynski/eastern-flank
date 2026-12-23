class_name RenderHeightfield
extends RefCounted
## The render heightfield (TASK-223d, ADR 0034 decision 3): the real ground height in metres on a
## square lattice of `cell_m` (25 m) over the map, independent of the hex grid, stored in square
## chunks of `chunk_cells` cells. Built from the DEM the map carries (one height per tile centre,
## `HexGrid.elevation_m`): linear between the three nearest tile centres, then box-blurred so that
## no tile shape is left; `height_m` is bilinear between the lattice points. Points are metres in
## the grid's world frame (x east, z south, tile (0, 0) at the origin), like WaterNetwork.
##
## Chunks are built by `prime(rect)` (each from the DEM and an apron of the blur radius, so a chunk
## never needs its neighbours and the result does not depend on the order); afterwards the field
## is read-only and safe to query from worker threads. A point in no built chunk reads the
## unsmoothed DEM (`dem_m`).

## Rows of the lattice sampled and lines blurred per part of a WorkSplit.
const _BAND := 64

var cell_m := 25.0
var chunk_cells := 64

var _metres_per_unit := 1.0
## The DEM as a dense offset-layout array (column, row) over the tiles' bounds; missing tiles are
## filled from their neighbours. Off the bounds the nearest edge tile is read.
var _dem := PackedFloat32Array()
var _low := Vector2i.ZERO
var _size := Vector2i.ZERO
var _radius := 0
var _passes := 0
## Vector2i chunk -> PackedFloat32Array of (chunk_cells + 1)^2 heights, row-major; lattice point
## (i, j) of chunk k lies at ((k.x * chunk_cells + i) * cell_m, (k.y * chunk_cells + j) * cell_m).
var _chunks: Dictionary = {}
## Callable(p: Vector2) -> metres instead of the tile DEM (`from_dem`), else empty.
var _sampler := Callable()
## Bounds (metres) of the source: the tile centres, or what `from_dem` was given.
var _bounds := Rect2()


## The field of `grid` (whose tiles carry `elevation_m`) with one world unit = `metres_per_unit`;
## `ring` (off-map axial tile -> metres, MapRing.heights, TASK-226a) continues the DEM past the
## map with real heights instead of the nearest edge tile.
func _init(
	grid: HexGrid, metres_per_unit: float, settings: WaterTerrainSettings = null, ring := {}
) -> void:
	var s := settings if settings != null else WaterTerrainSettings.shipped()
	cell_m = s.cell_m
	chunk_cells = s.chunk_cells
	_metres_per_unit = metres_per_unit
	_radius = roundi(s.smoothing_m / s.cell_m)
	_passes = s.smoothing_passes if _radius > 0 else 0
	if grid != null:
		_read_dem(grid, ring)


## A field over any DEM: `dem` = Callable(p: Vector2) -> metres, `bounds` the rectangle (metres)
## it describes (tests, and maps whose heights come from elsewhere).
static func from_dem(
	dem: Callable, bounds: Rect2, settings: WaterTerrainSettings = null
) -> RenderHeightfield:
	var field := RenderHeightfield.new(null, 1.0, settings)
	field._sampler = dem
	field._bounds = bounds
	return field


## Builds every chunk touching `rect` (metres). Not thread-safe: call before the field is shared.
## `split` (TASK-303) shares the rows between threads; the heights are the same bit for bit.
func prime(rect: Rect2, split: WorkSplit = null) -> void:
	var span := cell_m * chunk_cells
	var k0 := Vector2i(floori(rect.position.x / span), floori(rect.position.y / span))
	var k1 := Vector2i(floori(rect.end.x / span), floori(rect.end.y / span))
	var missing := false
	for ky in range(k0.y, k1.y + 1):
		for kx in range(k0.x, k1.x + 1):
			missing = missing or not _chunks.has(Vector2i(kx, ky))
	if not missing:
		return
	# One block for all the chunks (the apron is sampled once): a chunk comes out the same, to a
	# rounding step, whether it is built alone or with others.
	var apron := _radius * _passes
	var origin := k0 * chunk_cells - Vector2i(apron, apron)
	var dims := (k1 - k0 + Vector2i.ONE) * chunk_cells + Vector2i.ONE * (1 + 2 * apron)
	var parts := split if split != null else WorkSplit.new()
	var block := _block(origin, dims, parts)
	# The blur leaves the block column by column.
	var by_columns := _passes > 0
	var first := k0
	var made: Array = parts.bands(
		func(from: int, to: int) -> Array:
			var row: Array[PackedFloat32Array] = []
			for ky in range(from, to):
				for kx in k1.x - k0.x + 1:
					var at := Vector2i(kx, ky) * chunk_cells + Vector2i(apron, apron)
					row.append(_cut_chunk(block, dims, at, by_columns))
			return row,
		k1.y - k0.y + 1,
		1
	)
	for ky in made.size():
		for kx in k1.x - k0.x + 1:
			var key := first + Vector2i(kx, ky)
			if not _chunks.has(key):
				_chunks[key] = made[ky][kx]


## The chunk of `block` (`dims` lattice points, stored row by row or `by_columns`) from its point
## `at`, row-major.
func _cut_chunk(
	block: PackedFloat32Array, dims: Vector2i, at: Vector2i, by_columns: bool
) -> PackedFloat32Array:
	var inner := chunk_cells + 1
	var out := PackedFloat32Array()
	if not by_columns:
		for j in inner:
			var row := (at.y + j) * dims.x + at.x
			out.append_array(block.slice(row, row + inner))
		return out
	out.resize(inner * inner)
	for i in inner:
		var from := (at.x + i) * dims.y + at.y
		var to := i
		for o in range(from, from + inner):
			out[to] = block[o]
			to += inner
	return out


func chunk_count() -> int:
	return _chunks.size()


## The heights of chunk `key` ((chunk_cells + 1)^2, row-major), empty when it is not built.
func chunk(key: Vector2i) -> PackedFloat32Array:
	return _chunks.get(key, PackedFloat32Array())


## Adds to every built lattice point the offset grid `offsets` (`dims` values row-major, `step`
## metres apart from `origin`, bilinear in between; points off the grid get nothing). Not
## thread-safe: call before the field is shared (WaterTerrain pulls the ground towards a lake's rim
## with it, TASK-247). `split` (TASK-303) shares the chunks between threads.
func add_offsets(
	origin: Vector2,
	step: float,
	dims: Vector2i,
	offsets: PackedFloat32Array,
	split: WorkSplit = null
) -> void:
	var parts := split if split != null else WorkSplit.new()
	var keys: Array = _chunks.keys()
	var made: Array = parts.bands(
		_offset_chunks.bind(keys, origin, step, dims, offsets), keys.size(), 8
	)
	for part: Dictionary in made:
		_chunks.merge(part, true)


## The chunks among `keys[from .. to - 1]` that `add_offsets` changes, with their new heights.
func _offset_chunks(
	from: int,
	to: int,
	keys: Array,
	origin: Vector2,
	step: float,
	dims: Vector2i,
	offsets: PackedFloat32Array
) -> Dictionary:
	var result := {}
	var side := chunk_cells + 1
	var end := origin + Vector2(dims - Vector2i.ONE) * step
	var span := chunk_cells * cell_m
	for k in range(from, to):
		var key: Vector2i = keys[k]
		# Skip a chunk whose part of the grid is all zero (most of the map).
		var lo := ((Vector2(key) * span - origin) / step).floor()
		var hi := ((Vector2(key + Vector2i.ONE) * span - origin) / step).ceil()
		var i0 := clampi(int(lo.x), 0, dims.x - 1)
		var i1 := clampi(int(hi.x), 0, dims.x - 1)
		var j0 := clampi(int(lo.y), 0, dims.y - 1)
		var j1 := clampi(int(hi.y), 0, dims.y - 1)
		var any := false
		for gj in range(j0, j1 + 1):
			for gi in range(i0, i1 + 1):
				if offsets[gj * dims.x + gi] != 0.0:
					any = true
					break
			if any:
				break
		if not any:
			continue
		var heights: PackedFloat32Array = _chunks[key]
		var changed := false
		for b in side:
			var z := (key.y * chunk_cells + b) * cell_m
			if z < origin.y or z > end.y:
				continue
			var fz := (z - origin.y) / step
			var j := mini(floori(fz), dims.y - 2)
			var v := fz - j
			for a in side:
				var x := (key.x * chunk_cells + a) * cell_m
				if x < origin.x or x > end.x:
					continue
				var fx := (x - origin.x) / step
				var i := mini(floori(fx), dims.x - 2)
				var u := fx - i
				var o := j * dims.x + i
				var o00 := offsets[o]
				var o10 := offsets[o + 1]
				var o01 := offsets[o + dims.x]
				var o11 := offsets[o + dims.x + 1]
				if o00 == 0.0 and o10 == 0.0 and o01 == 0.0 and o11 == 0.0:
					continue
				heights[b * side + a] += lerpf(lerpf(o00, o10, u), lerpf(o01, o11, u), v)
				changed = true
		if changed:
			result[key] = heights
	return result


## Bytes held by the built chunks.
func memory_bytes() -> int:
	return _chunks.size() * (chunk_cells + 1) * (chunk_cells + 1) * 4


## The smoothed ground height in metres at `p` (metres).
func height_m(p: Vector2) -> float:
	var fx := p.x / cell_m
	var fz := p.y / cell_m
	var i := floori(fx)
	var j := floori(fz)
	var key := Vector2i(floori(float(i) / chunk_cells), floori(float(j) / chunk_cells))
	var heights: PackedFloat32Array = _chunks.get(key, PackedFloat32Array())
	if heights.is_empty():
		return dem_m(p)
	var side := chunk_cells + 1
	var a := i - key.x * chunk_cells
	var b := j - key.y * chunk_cells
	var u := fx - i
	var v := fz - j
	var o := b * side + a
	var top := lerpf(heights[o], heights[o + 1], u)
	var bottom := lerpf(heights[o + side], heights[o + side + 1], u)
	return lerpf(top, bottom, v)


## `height_m` at every point of `ps`, bit for bit, in one call (TASK-278: consecutive points of
## one chunk share its lookup).
func heights_m(ps: PackedVector2Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(ps.size())
	var side := chunk_cells + 1
	var last := Vector2i(1 << 30, 1 << 30)
	var heights := PackedFloat32Array()
	for k in ps.size():
		var p := ps[k]
		var fx := p.x / cell_m
		var fz := p.y / cell_m
		var i := floori(fx)
		var j := floori(fz)
		var key := Vector2i(floori(float(i) / chunk_cells), floori(float(j) / chunk_cells))
		if key != last:
			last = key
			heights = _chunks.get(key, PackedFloat32Array())
		if heights.is_empty():
			out[k] = dem_m(p)
			continue
		var o := (j - key.y * chunk_cells) * side + i - key.x * chunk_cells
		var u := fx - i
		var top := lerpf(heights[o], heights[o + 1], u)
		var bottom := lerpf(heights[o + side], heights[o + side + 1], u)
		out[k] = lerpf(top, bottom, fz - j)
	return out


## The unsmoothed DEM at `p` (metres): linear over the triangle of the three nearest tile centres
## (as HexDem), the nearest edge tile off the grid.
func dem_m(p: Vector2) -> float:
	if _sampler.is_valid():
		return _sampler.call(p)
	if _size.x <= 0:
		return 0.0
	var size := Hex.SIZE
	var x := p.x / _metres_per_unit
	var z := p.y / _metres_per_unit
	var q := (Hex.SQRT3 / 3.0 * x - z / 3.0) / size
	var r := (2.0 / 3.0 * z) / size
	var q0 := floori(q)
	var r0 := floori(r)
	var fq := q - q0
	var fr := r - r0
	if fq + fr <= 1.0:
		return (1.0 - fq - fr) * _tile(q0, r0) + fq * _tile(q0 + 1, r0) + fr * _tile(q0, r0 + 1)
	return (
		(fq + fr - 1.0) * _tile(q0 + 1, r0 + 1)
		+ (1.0 - fr) * _tile(q0 + 1, r0)
		+ (1.0 - fq) * _tile(q0, r0 + 1)
	)


## The rectangle (metres) the source spans: the tile centres of the DEM, or the `from_dem` bounds.
func bounds() -> Rect2:
	return _bounds


func _tile(q: int, r: int) -> float:
	var col := clampi(q + floori(r / 2.0) - _low.x, 0, _size.x - 1)
	var row := clampi(r - _low.y, 0, _size.y - 1)
	return _dem[row * _size.x + col]


func _read_dem(grid: HexGrid, ring: Dictionary) -> void:
	var low := Vector2i(1 << 30, 1 << 30)
	var high := Vector2i(-(1 << 30), -(1 << 30))
	for c in grid.coords():
		if grid.has_elevation_m(c):
			var o := MapTiles.axial_to_offset(c)
			low = Vector2i(mini(low.x, o.x), mini(low.y, o.y))
			high = Vector2i(maxi(high.x, o.x), maxi(high.y, o.y))
	if low.x > high.x:
		return
	for c: Vector2i in ring:
		var o := MapTiles.axial_to_offset(c)
		low = Vector2i(mini(low.x, o.x), mini(low.y, o.y))
		high = Vector2i(maxi(high.x, o.x), maxi(high.y, o.y))
	_low = low
	_size = high - low + Vector2i.ONE
	_dem.resize(_size.x * _size.y)
	for k in 4:
		var o := low + Vector2i((_size.x - 1) * (k % 2), (_size.y - 1) * int(k >= 2))
		var w := Hex.to_world(MapTiles.offset_to_axial(o.x, o.y), Hex.SIZE)
		var at := Vector2(w.x, w.z) * _metres_per_unit
		_bounds = Rect2(at, Vector2.ZERO) if k == 0 else _bounds.expand(at)
	var known := PackedByteArray()
	known.resize(_dem.size())
	for c in grid.coords():
		if grid.has_elevation_m(c):
			var o := MapTiles.axial_to_offset(c) - low
			_dem[o.y * _size.x + o.x] = grid.elevation_m(c)
			known[o.y * _size.x + o.x] = 1
	for c: Vector2i in ring:
		if grid.has_tile(c):
			continue
		var o := MapTiles.axial_to_offset(c) - low
		_dem[o.y * _size.x + o.x] = ring[c]
		known[o.y * _size.x + o.x] = 1
	# A missing tile (a ragged grid) takes the nearest known tile of its row, else the row above.
	for row in _size.y:
		for col in _size.x:
			var i := row * _size.x + col
			if known[i] == 1:
				continue
			var best := -1
			for d in _size.x:
				if col - d >= 0 and known[i - d] == 1:
					best = i - d
					break
				if col + d < _size.x and known[i + d] == 1:
					best = i + d
					break
			if best < 0 and row > 0:
				best = i - _size.x
			_dem[i] = _dem[best] if best >= 0 else 0.0


## The smoothed heights of the `dims` lattice points from `origin`; only the points at least the
## blur apron from the border are exact. Row-major without a blur pass, else column-major (each
## `_blur` leaves its lines one after the other).
func _block(origin: Vector2i, dims: Vector2i, split: WorkSplit) -> PackedFloat32Array:
	var grid := _joined(split.bands(_sample_rows.bind(origin, dims), dims.y, _BAND))
	for k in _passes:
		grid = _blur(grid, dims.x, dims.y, k == 0, split)
		grid = _blur(grid, dims.y, dims.x, false, split)
	return grid


static func _joined(parts: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for part: PackedFloat32Array in parts:
		out.append_array(part)
	return out


## The unsmoothed DEM at the rows `from` .. `to` - 1 of the `dims` lattice points from `origin`.
func _sample_rows(from: int, to: int, origin: Vector2i, dims: Vector2i) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(dims.x * (to - from))
	var start := origin + Vector2i(0, from)
	if _sampler.is_valid() or _size.x <= 0:
		for j in to - from:
			var z := (start.y + j) * cell_m
			for i in dims.x:
				grid[j * dims.x + i] = dem_m(Vector2((start.x + i) * cell_m, z))
	else:
		_sample_tiles(grid, start, Vector2i(dims.x, to - from))
	return grid


## `dem_m` of the tile DEM at the lattice points `origin` + (i, j) of a `dims` block, inlined (the
## load-time hot loop).
func _sample_tiles(grid: PackedFloat32Array, origin: Vector2i, dims: Vector2i) -> void:
	var i0 := origin.x
	var j0 := origin.y
	var to_q := Hex.SQRT3 / 3.0 / (Hex.SIZE * _metres_per_unit)
	var to_r := 2.0 / 3.0 / (Hex.SIZE * _metres_per_unit)
	var width := _size.x
	var last_col := _size.x - 1
	var last_row := _size.y - 1
	for j in dims.y:
		var z := (j0 + j) * cell_m
		var r := z * to_r
		var r0 := floori(r)
		var fr := r - r0
		var row0 := clampi(r0 - _low.y, 0, last_row) * width
		var row1 := clampi(r0 + 1 - _low.y, 0, last_row) * width
		var shift0 := floori(r0 / 2.0) - _low.x
		var shift1 := floori((r0 + 1) / 2.0) - _low.x
		var q_z := z * to_r * 0.5
		var row := j * dims.x
		for i in dims.x:
			var q := (i0 + i) * cell_m * to_q - q_z
			var q0 := floori(q)
			var fq := q - q0
			var h00 := _dem[row0 + clampi(q0 + shift0, 0, last_col)]
			var h10 := _dem[row0 + clampi(q0 + 1 + shift0, 0, last_col)]
			var h01 := _dem[row1 + clampi(q0 + shift1, 0, last_col)]
			if fq + fr <= 1.0:
				grid[row + i] = (1.0 - fq - fr) * h00 + fq * h10 + fr * h01
			else:
				var h11 := _dem[row1 + clampi(q0 + 1 + shift1, 0, last_col)]
				grid[row + i] = (fq + fr - 1.0) * h11 + (1.0 - fr) * h10 + (1.0 - fq) * h01


## One box blur of radius `_radius` along `lines` lines of `length` values, stored one after the
## other in `values` (`in_lines`) or across it (value n of every line together); the result holds
## the lines one after the other. A running sum in 64-bit floats (stored as 32-bit, so the block a
## point is built in leaves at most a rounding step); the border reads are clamped (the apron
## absorbs them).
func _blur(
	values: PackedFloat32Array, length: int, lines: int, in_lines: bool, split: WorkSplit
) -> PackedFloat32Array:
	return _joined(split.bands(_blur_lines.bind(values, length, lines, in_lines), lines, _BAND))


## Lines `from` .. `to` - 1 of `_blur`.
func _blur_lines(
	from: int, to: int, values: PackedFloat32Array, length: int, lines: int, in_lines: bool
) -> PackedFloat32Array:
	var step := 1 if in_lines else lines
	var line_step := length if in_lines else 1
	var out := PackedFloat32Array()
	out.resize((to - from) * length)
	var inv := 1.0 / (2 * _radius + 1)
	var last := length - 1
	var at := 0
	for line in range(from, to):
		var base := line * line_step
		var sum := 0.0
		for k in range(-_radius, _radius + 1):
			sum += values[base + clampi(k, 0, last) * step]
		for n in length:
			out[at] = sum * inv
			at += 1
			sum += values[base + mini(n + _radius + 1, last) * step]
			sum -= values[base + maxi(n - _radius, 0) * step]
	return out
