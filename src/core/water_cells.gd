class_name WaterCells
extends RefCounted
## Grid-cell helpers of WaterTerrain's indices (pure, build time only): the compressed cell index,
## the cells a box or a capsule (the points within `r` of a segment) reaches into, and the dry
## raster (TASK-275q). Grids lie on an origin with square cells of `size` metres.

## The dry raster's zone pass takes at most this many consecutive reach segments as one capsule.
const ZONE_RUN := 8
## Rows of the dry raster / of the box index per part of a WorkSplit (TASK-303).
const DRY_BAND := 128
const INDEX_BAND := 48


## Cells of `size` covering `box`, at least one a side.
static func grid_dims(box: Rect2, size: float) -> Vector2i:
	return Vector2i(maxi(ceili(box.size.x / size), 1), maxi(ceili(box.size.y / size), 1))


## Appends (cell, `value`) to `pairs` for every cell touching `box`.
static func register(
	pairs: PackedInt32Array, origin: Vector2, dims: Vector2i, size: float, box: Rect2, value: int
) -> void:
	var c0 := Vector2i(
		floori((box.position.x - origin.x) / size), floori((box.position.y - origin.y) / size)
	)
	var c1 := Vector2i(floori((box.end.x - origin.x) / size), floori((box.end.y - origin.y) / size))
	for cz in range(maxi(c0.y, 0), mini(c1.y, dims.y - 1) + 1):
		for cx in range(maxi(c0.x, 0), mini(c1.x, dims.x - 1) + 1):
			pairs.append(cz * dims.x + cx)
			pairs.append(value)


## The compressed index (`compress`) of numbered boxes: `box_of` (Callable(k: int) -> Rect2) for
## k in 0 .. `count` - 1, each registered in every cell it touches (`register`), a cell's values
## ascending. Made in bands of rows (`split`).
static func index_boxes(
	box_of: Callable, count: int, origin: Vector2, dims: Vector2i, size: float, split: WorkSplit
) -> Array[PackedInt32Array]:
	# Per box its cells (first column, first row, last column, last row), clipped to the grid.
	var cells: Array = split.bands(
		func(from: int, to: int) -> PackedInt32Array:
			var out := PackedInt32Array()
			for k in range(from, to):
				var box: Rect2 = box_of.call(k)
				out.append(maxi(floori((box.position.x - origin.x) / size), 0))
				out.append(maxi(floori((box.position.y - origin.y) / size), 0))
				out.append(mini(floori((box.end.x - origin.x) / size), dims.x - 1))
				out.append(mini(floori((box.end.y - origin.y) / size), dims.y - 1))
			return out,
		count,
		2048
	)
	var spans := PackedInt32Array()
	for part: PackedInt32Array in cells:
		spans.append_array(part)
	var parts: Array = split.bands(_index_rows.bind(spans, dims.x), dims.y, INDEX_BAND)
	var starts := PackedInt32Array([0])
	var values := PackedInt32Array()
	for part: Array in parts:
		var base := values.size()
		var ends: PackedInt32Array = part[0]
		if base > 0:
			for c in ends.size():
				ends[c] += base
		starts.append_array(ends)
		values.append_array(part[1])
	return [starts, values]


## The rows `from` .. `to` - 1 of `index_boxes`: [the end of every cell's values within the band,
## the values].
static func _index_rows(from: int, to: int, spans: PackedInt32Array, width: int) -> Array:
	var ends := PackedInt32Array()
	ends.resize((to - from) * width)
	var inside := PackedInt32Array()
	for o in range(0, spans.size(), 4):
		var y0 := maxi(spans[o + 1], from)
		var y1 := mini(spans[o + 3], to - 1)
		if y0 > y1:
			continue
		inside.append(o)
		for y in range(y0, y1 + 1):
			var row := (y - from) * width
			for c in range(row + spans[o], row + spans[o + 2] + 1):
				ends[c] += 1
	var fill := PackedInt32Array()
	fill.resize(ends.size())
	var total := 0
	for c in ends.size():
		fill[c] = total
		total += ends[c]
		ends[c] = total
	var values := PackedInt32Array()
	values.resize(total)
	for o in inside:
		for y in range(maxi(spans[o + 1], from), mini(spans[o + 3], to - 1) + 1):
			var row := (y - from) * width
			for c in range(row + spans[o], row + spans[o + 2] + 1):
				values[fill[c]] = o >> 2
				fill[c] += 1
	return [ends, values]


## Appends (cell, `value`) to `pairs` for every cell the capsule of radius `r` around segment
## `a`-`b` meets (`capsule_rows`).
static func register_capsule(
	pairs: PackedInt32Array,
	a: Vector2,
	b: Vector2,
	r: float,
	origin: Vector2,
	size: float,
	dims: Vector2i,
	value: int
) -> void:
	var rows := capsule_rows(a, b, r, origin, size, dims)
	for k in range(0, rows.size(), 3):
		for i in range(rows[k + 1], rows[k + 2] + 1):
			pairs.append(rows[k] * dims.x + i)
			pairs.append(value)


## (cell, value) `pairs` as a compressed index: [starts (count + 1), values], values of a cell in
## the order they were registered.
static func compress(pairs: PackedInt32Array, count: int) -> Array[PackedInt32Array]:
	var starts := PackedInt32Array()
	starts.resize(count + 1)
	for k in range(0, pairs.size(), 2):
		starts[pairs[k] + 1] += 1
	for c in count:
		starts[c + 1] += starts[c]
	var fill := starts.duplicate()
	var values := PackedInt32Array()
	values.resize(pairs.size() / 2)
	for k in range(0, pairs.size(), 2):
		values[fill[pairs[k]]] = pairs[k + 1]
		fill[pairs[k]] += 1
	return [starts, values]


## The cells of the grid (`size` metres, `dims` cells, from `origin`) that the capsule of radius
## `r` around segment `a`-`b` meets: triples (row, first column, last column), rows in order; only
## the rows `from` .. `to` - 1 (`to` -1: all).
static func capsule_rows(
	a: Vector2,
	b: Vector2,
	r: float,
	origin: Vector2,
	size: float,
	dims: Vector2i,
	from := 0,
	to := -1
) -> PackedInt32Array:
	var rows := PackedInt32Array()
	var j0 := maxi(floori((minf(a.y, b.y) - r - origin.y) / size), from)
	var j1 := mini(floori((maxf(a.y, b.y) + r - origin.y) / size), (dims.y if to < 0 else to) - 1)
	if j0 > j1:
		return rows
	var ab := b - a
	var n := Vector2(-ab.y, ab.x).normalized() * r
	for j in range(j0, j1 + 1):
		var z0 := origin.y + j * size
		var z1 := z0 + size
		# The capsule within the row's band: its two end discs and its two side lines.
		var span := _disc_span(a, r, z0, z1)
		var other := _disc_span(b, r, z0, z1)
		span = Vector2(minf(span.x, other.x), maxf(span.y, other.y))
		if n != Vector2.ZERO:
			other = _line_span(a + n, b + n, z0, z1)
			span = Vector2(minf(span.x, other.x), maxf(span.y, other.y))
			other = _line_span(a - n, b - n, z0, z1)
			span = Vector2(minf(span.x, other.x), maxf(span.y, other.y))
		if span.x > span.y:
			continue
		var i0 := maxi(floori((span.x - origin.x) / size), 0)
		var i1 := mini(floori((span.y - origin.x) / size), dims.x - 1)
		if i0 <= i1:
			rows.append_array([j, i0, i1])
	return rows


## The raster of `t` (its indices built): per cell of WaterTerrain.DRY_CELL_M over `t.area`, 0 where
## an index does not cover the cell, a shore cell it touches has shore edges or lies in a body, or
## a reach segment's half width plus DRY_MARGIN_M reaches into it; else DRY_CELL where a segment's
## zone does, else DEM_CELL – each with `slack` metres to spare. The shaping provably returns the
## DEM in a DEM_CELL, and `_dry` is true in both. Made in bands of rows (`split`).
static func dry_raster(t: WaterTerrain, slack: float, split: WorkSplit = null) -> PackedByteArray:
	var parts := split if split != null else WorkSplit.new()
	var rows := grid_dims(t.area, WaterTerrain.DRY_CELL_M).y
	var cells := PackedByteArray()
	for part: PackedByteArray in parts.bands(
		_dry_rows.bind(t, slack, _zone_capsules(t, slack)), rows, DRY_BAND
	):
		cells.append_array(part)
	return cells


## The zones of `t`'s reach segments as capsules (ax, az, bx, bz, radius) for the dry raster.
static func _zone_capsules(t: WaterTerrain, slack: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	# The zones are wide (tens of metres): up to ZONE_RUN consecutive segments of a reach count as
	# one capsule around their chord, its radius grown by how far the run's vertices lie off the
	# chord (a superset of their capsules).
	var seg := t._seg
	var stride := WaterTerrain.STRIDE
	var count := seg.size() / stride
	var s := 0
	while s < count:
		var a := Vector2(seg[s * stride], seg[s * stride + 1])
		var last := s
		while (
			last + 1 < count
			and last - s + 1 < ZONE_RUN
			and seg[(last + 1) * stride] == seg[last * stride + 2]
			and seg[(last + 1) * stride + 1] == seg[last * stride + 3]
		):
			last += 1
		var b := Vector2(seg[last * stride + 2], seg[last * stride + 3])
		var r := 0.0
		var off := 0.0
		for k in range(s, last + 1):
			r = maxf(r, seg[k * stride + stride - 1])
			var v := Vector2(seg[k * stride + 2], seg[k * stride + 3])
			off = maxf(off, a.lerp(b, WaterGeom.project(v, a, b)).distance_to(v))
		out.append_array([a.x, a.y, b.x, b.y, r + off + slack])
		s = last + 1
	return out


## The rows `from` .. `to` - 1 of the dry raster; `zones` from `_zone_capsules`.
static func _dry_rows(
	from: int, to: int, t: WaterTerrain, slack: float, zones: PackedFloat64Array
) -> PackedByteArray:
	var c := WaterTerrain.DRY_CELL_M
	var dims := grid_dims(t.area, c)
	var w := dims.x
	var origin := t.area.position
	var cells := PackedByteArray()
	cells.resize(w * (to - from))
	cells.fill(WaterTerrain.DEM_CELL)
	# Lowest last, so each pass simply writes its value: the zones, then the water of every
	# reach segment.
	for z in range(0, zones.size(), 5):
		var p0 := Vector2(zones[z], zones[z + 1])
		var p1 := Vector2(zones[z + 2], zones[z + 3])
		_fill_capsule(cells, p0, p1, zones[z + 4], origin, dims, WaterTerrain.DRY_CELL, from, to)
	var seg := t._seg
	var stride := WaterTerrain.STRIDE
	var end := WaterTerrain._END
	for o in range(0, seg.size(), stride):
		var hw := maxf(seg[o + 5], seg[o + 5 + end]) + WaterTerrain.DRY_MARGIN_M
		var p0 := Vector2(seg[o], seg[o + 1])
		var p1 := Vector2(seg[o + 2], seg[o + 3])
		_fill_capsule(cells, p0, p1, hw + slack, origin, dims, 0, from, to)
	# Shore cells with edges (their band) or in a body, a run of them in a row at a time.
	var sc := t._shore_cell
	var sw := t._shore_dims.x
	for sj in t._shore_dims.y:
		var j0 := maxi(floori((sj * sc - slack) / c), from)
		var j1 := mini(floori(((sj + 1) * sc + slack) / c), to - 1)
		if j0 > j1:
			continue
		var si := 0
		while si < sw:
			var k := sj * sw + si
			if t._inside[k] == 0 and t._edge_start[k] == t._edge_start[k + 1]:
				si += 1
				continue
			var first := si
			while (
				si + 1 < sw
				and (t._inside[k + 1] != 0 or t._edge_start[k + 1] != t._edge_start[k + 2])
			):
				si += 1
				k += 1
			var i0 := maxi(floori((first * sc - slack) / c), 0)
			var i1 := mini(floori(((si + 1) * sc + slack) / c), w - 1)
			for j in range(j0 - from, j1 - from + 1):
				_write(cells, j * w + i0, j * w + i1 + 1, 0)
			si += 1
	# Beyond what both indices cover the queries ask the network.
	var cover := Vector2(
		minf(t._seg_dims.x * t.settings.index_cell_m, t._shore_dims.x * sc),
		minf(t._seg_dims.y * t.settings.index_cell_m, t._shore_dims.y * sc)
	)
	var last := Vector2i(
		maxi(floori((cover.x - slack) / c) - 1, 0), maxi(floori((cover.y - slack) / c) - 1, 0)
	)
	for j in to - from:
		_write(cells, j * w + mini(last.x, w), (j + 1) * w, 0)
	_write(cells, clampi(last.y - from, 0, to - from) * w, cells.size(), 0)
	return cells


## The carve raster of `t` (TASK-278), on the dry raster's cells: 1 where no reach segment's widest
## half width plus `reach` (+ `slack`) meets the cell, so a carve fade up to `reach` lowers and
## lifts nothing there (`WaterTerrain.drawn_height_at`), else 0. Up to ZONE_RUN consecutive
## segments of a reach count as one capsule around their chord, grown as in `dry_raster` (a
## superset of their capsules).
static func carve_raster(t: WaterTerrain, reach: float, slack: float) -> PackedByteArray:
	var dims := grid_dims(t.area, WaterTerrain.DRY_CELL_M)
	var cells := PackedByteArray()
	cells.resize(dims.x * dims.y)
	cells.fill(1)
	var seg := t._seg
	var stride := WaterTerrain.STRIDE
	var end := WaterTerrain._END
	var count := seg.size() / stride
	var s := 0
	while s < count:
		var a := Vector2(seg[s * stride], seg[s * stride + 1])
		var last := s
		while (
			last + 1 < count
			and last - s + 1 < ZONE_RUN
			and seg[(last + 1) * stride] == seg[last * stride + 2]
			and seg[(last + 1) * stride + 1] == seg[last * stride + 3]
		):
			last += 1
		var b := Vector2(seg[last * stride + 2], seg[last * stride + 3])
		var hw := 0.0
		var off := 0.0
		for k in range(s, last + 1):
			hw = maxf(hw, maxf(seg[k * stride + 5], seg[k * stride + 5 + end]))
			var v := Vector2(seg[k * stride + 2], seg[k * stride + 3])
			off = maxf(off, a.lerp(b, WaterGeom.project(v, a, b)).distance_to(v))
		_fill_capsule(cells, a, b, hw + off + reach + slack, t.area.position, dims, 0)
		s = last + 1
	return cells


## Sets the cells of the raster (DRY_CELL_M, `dims`, from `origin`) that the capsule of radius `r`
## around `a`-`b` meets to `value`; `cells` holds only its rows `from` .. `to` - 1 (`to` -1: all).
static func _fill_capsule(
	cells: PackedByteArray,
	a: Vector2,
	b: Vector2,
	r: float,
	origin: Vector2,
	dims: Vector2i,
	value: int,
	from := 0,
	to := -1
) -> void:
	var rows := capsule_rows(a, b, r, origin, WaterTerrain.DRY_CELL_M, dims, from, to)
	for k in range(0, rows.size(), 3):
		var row := (rows[k] - from) * dims.x
		_write(cells, row + rows[k + 1], row + rows[k + 2] + 1, value)


## Sets `cells[from .. to - 1]` to `value`, eight a write where it can.
static func _write(cells: PackedByteArray, from: int, to: int, value: int) -> void:
	var bytes := value * 0x0101010101010101
	var i := from
	while i + 8 <= to:
		cells.encode_u64(i, bytes)
		i += 8
	while i < to:
		cells[i] = value
		i += 1


## The x span of the disc of radius `r` around `c` within the band z0 <= z <= z1 (empty: x > y).
static func _disc_span(c: Vector2, r: float, z0: float, z1: float) -> Vector2:
	var dz := 0.0 if c.y >= z0 and c.y <= z1 else minf(absf(c.y - z0), absf(c.y - z1))
	if dz > r:
		return Vector2(INF, -INF)
	var half := sqrt(r * r - dz * dz)
	return Vector2(c.x - half, c.x + half)


## The x span of segment `p0`-`p1` within the band z0 <= z <= z1 (empty: x > y).
static func _line_span(p0: Vector2, p1: Vector2, z0: float, z1: float) -> Vector2:
	var t0 := 0.0
	var t1 := 1.0
	var dz := p1.y - p0.y
	if dz == 0.0:
		if p0.y < z0 or p0.y > z1:
			return Vector2(INF, -INF)
	else:
		var u0 := (z0 - p0.y) / dz
		var u1 := (z1 - p0.y) / dz
		t0 = maxf(t0, minf(u0, u1))
		t1 = minf(t1, maxf(u0, u1))
		if t0 > t1:
			return Vector2(INF, -INF)
	var x0 := lerpf(p0.x, p1.x, t0)
	var x1 := lerpf(p0.x, p1.x, t1)
	return Vector2(minf(x0, x1), maxf(x0, x1))
