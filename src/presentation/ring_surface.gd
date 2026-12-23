class_name RingSurface
extends TerrainSurface
## The drawn surface of an authored map (TASK-204): the map's
## TerrainSurface inside, continued past the map's edge by a DEM field instead of dropping to 0, so
## the border is no raised step of hexes. The DEM field interpolates the tile elevations linearly
## between the three tile centres around a point (a triangulated DEM: no plateau, no hex outline),
## using the virtual off-map tiles of `virtual` (the theatre layer's real DEM, TheatreMargin, or the
## nearest map tile where the layer has none). Inside a border tile the surface blends from the
## map's own surface at its centre to the DEM field at its edge towards the off-map tiles
## (`edge_ramp`), off the map it is the DEM field: continuous everywhere, and the map's interior
## (rivers, lakes, TASK-223d) is untouched. With water built over the map and its ring
## (TASK-226b, `use_ring_water`) the ground is that water's terrain on and off the map instead –
## the real DEM carved by the off-map rivers and lakes, one surface across the border; the DEM
## field stays beyond it. View-only: no rule reads TerrainSurface.

## Per triangle k around a tile centre (the neighbour offsets k and k + 1 of `corners`): a.x, a.y,
## b.x, b.y and their determinant, as `corners` computes them.
static var _wedges: PackedFloat64Array = _wedge_table()
## The angle (atan2(z, x)) of the neighbour offset 0 and the turn (+1 / -1) from one to the next.
static var _wedge_start := atan2(_wedges[1], _wedges[0])
static var _wedge_turn := signf(angle_difference(_wedge_start, atan2(_wedges[6], _wedges[5])))

## Off-map axial tile -> game elevation, and the subset that comes from a real DEM.
var _virtual: Dictionary = {}
var _real: Dictionary = {}
## On-map tiles with an off-map neighbour.
var _border: Dictionary = {}
## Metres -> game elevation of the map (WaterTerrain.vertical_of), x = 0 when it has no metres.
var _vertical := Vector2.ZERO
## Every tile of the DEM field (map and virtual) -> its `tile_elevation`, filled once (TASK-275q:
## one lookup per corner).
var _elevations: Dictionary = {}
## World rectangle over which `water` was built with the map's ring (TASK-226b,
## WaterTerrain.for_ring: its heightfield reads the real DEM past the map and its network holds
## the off-map water): there the ground is the water's terrain on and off the map, with no blend
## into the DEM field at the border (one surface by construction). Empty (`use_ring_water` not
## called): the map's own water only, blended into the DEM field on the border tiles (TASK-204).
var _water_ring := Rect2()


## `virtual`: off-map axial tile -> game elevation; `real`: the tiles of it that come from a DEM.
func _init(grid: HexGrid, virtual: Dictionary, real: Dictionary = {}) -> void:
	super(grid)
	_virtual = virtual
	_real = real
	for c in grid.coords():
		for n in Hex.neighbors(c):
			if not grid.has_tile(n):
				_border[c] = true
				break
	if WaterTerrain._has_metres(grid):
		_vertical = WaterTerrain.vertical_of(grid, MapScale.metres_per_unit)
	for c in grid.coords():
		_elevations[c] = _elevation_of(c)
	for c: Vector2i in virtual:
		_elevations[c] = _elevation_of(c)


## The off-map tiles (axial) whose centres lie within `rect` grown by two hexes, each with the
## elevation of its nearest map tile (the edge clamp, where no DEM is known).
static func edge_clamp(grid: HexGrid, rect: Rect2) -> Dictionary:
	var result := {}
	# The map's offset bounds: a rectangular map's nearest tile is the clamped one (the ring
	# search from there only for maps of another shape).
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	for c in grid.coords():
		var o := MapTiles.axial_to_offset(c)
		low = low.min(o)
		high = high.max(o)
	var span := high - low + Vector2i.ONE
	var rectangular := span.x * span.y == grid.coords().size()
	for c in off_map_tiles(grid, rect):
		var nearest := c
		if rectangular:
			var o := MapTiles.axial_to_offset(c).clamp(low, high)
			nearest = MapTiles.offset_to_axial(o.x, o.y)
		else:
			nearest = nearest_tile(grid, c)
		result[c] = grid.elevation(nearest)
	return result


## The ring surface of `grid` over the off-map tiles within `outer`: the real DEM where one is
## known – the MapRing's (`ring`, TASK-226b: its tile heights, the same DEM the water's ring
## reads), else the theatre layer's (`theatre`), on maps with real metres – the nearest map tile
## elsewhere. Pure (a worker thread may make it while nothing else reads the theatre's layer; a
## made MapRing reads no layer).
static func of_map(
	grid: HexGrid, outer: Rect2, theatre: TheatreMargin, ring: MapRing = null
) -> RingSurface:
	var virtual := edge_clamp(grid, outer)
	var real := {}
	if (theatre != null or ring != null) and WaterTerrain._has_metres(grid):
		var vertical := WaterTerrain.vertical_of(grid, MapScale.metres_per_unit)
		for c: Vector2i in virtual:
			var metres := NAN
			if ring != null:
				if ring.heights.has(c):
					metres = ring.heights[c]
				else:
					var at := Hex.to_world(c, Hex.SIZE)
					metres = ring.metres_at(at.x, at.z)
			if is_nan(metres) and theatre != null:
				var w := Hex.to_world(c, Hex.SIZE)
				metres = theatre.metres_at(w.x, w.z)
			if not is_nan(metres):
				virtual[c] = metres * vertical.x + vertical.y
				real[c] = true
	return RingSurface.new(grid, virtual, real)


## Off-map axial tiles whose centres lie within `rect` grown by two hexes.
static func off_map_tiles(grid: HexGrid, rect: Rect2) -> Array[Vector2i]:
	var outer := rect.grow(2.0)
	var result: Array[Vector2i] = []
	var r0 := floori(outer.position.y / 1.5)
	var r1 := ceili(outer.end.y / 1.5)
	for r in range(r0, r1 + 1):
		var q0 := floori(outer.position.x / Hex.SQRT3 - r / 2.0)
		var q1 := ceili(outer.end.x / Hex.SQRT3 - r / 2.0)
		for q in range(q0, q1 + 1):
			var c := Vector2i(q, r)
			if not grid.has_tile(c):
				result.append(c)
	return result


## The map tile nearest to tile `c` (hex rings around it; ties to the lowest (q, r)).
static func nearest_tile(grid: HexGrid, c: Vector2i) -> Vector2i:
	if grid.has_tile(c) or grid.coords().is_empty():
		return c
	var radius := 1
	while true:
		var best := Vector2i.ZERO
		var found := false
		for t in BackdropTypes._ring(c, radius):
			if grid.has_tile(t) and (not found or t.x < best.x or (t.x == best.x and t.y < best.y)):
				best = t
				found = true
		if found:
			return best
		radius += 1
	return c


## Whether the DEM field at (x, z) comes from real heights only (all three corner tiles on the map
## or from the layer's DEM).
func is_real(x: float, z: float) -> bool:
	var corners := corners(x, z)
	for k in 3:
		var c: Vector2i = corners[k]
		if not _grid.has_tile(c) and not _real.has(c):
			return false
	return true


# The own hex of a point is found once per query and the corner weights are computed in place
# (TASK-275q): an interior tile (no off-map neighbour) is the map's own surface, a border tile and
# an off-map point read the DEM field without the `corners` Array. Same values as through it.


## Makes `water` (set first; built over the map and its ring by WaterTerrain.for_ring) the ground
## wherever its heightfield has the real DEM (TASK-226b): the ring ground is then carved by the
## off-map rivers and lakes like the map, and agrees with the water at the border exactly. Call
## before the surface is shared with worker threads.
func use_ring_water() -> void:
	if water == null or water.heightfield == null:
		return
	var b := water.heightfield.bounds()
	_water_ring = Rect2(b.position / water.metres_per_unit, b.size / water.metres_per_unit)


## Whether the ground at (x, z) is the ring water's terrain (`use_ring_water`).
func ring_water_at(x: float, z: float) -> bool:
	return _water_ring.has_point(Vector2(x, z))


func height_at(x: float, z: float) -> float:
	if water != null:
		if _water_ring.has_point(Vector2(x, z)):
			return water.height_at(x, z)
		var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
		if _grid.has_tile(c):
			return _water_height(c, x, z, water.height_at(x, z))
	return base_height_at(x, z)


func drawn_height_at(x: float, z: float, step: float) -> float:
	if water != null:
		if _water_ring.has_point(Vector2(x, z)):
			return water.drawn_height_at(x, z, step)
		var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
		if _grid.has_tile(c):
			return _water_height(c, x, z, water.drawn_height_at(x, z, step))
	return base_height_at(x, z)


func drawn_heights_at(
	xs: PackedFloat64Array, zs: PackedFloat64Array, step: float
) -> PackedFloat64Array:
	if water == null or not _water_ring.has_area():
		return super(xs, zs, step)
	# With the ring water every point it covers is one WaterTerrain batch (as drawn_height_at).
	var out := PackedFloat64Array()
	out.resize(xs.size())
	var wx := PackedFloat64Array()
	var wz := PackedFloat64Array()
	var at := PackedInt32Array()
	for k in xs.size():
		if _water_ring.has_point(Vector2(xs[k], zs[k])):
			wx.append(xs[k])
			wz.append(zs[k])
			at.append(k)
		else:
			out[k] = drawn_height_at(xs[k], zs[k], step)
	var heights := water.drawn_heights(wx, wz, step)
	for m in at.size():
		out[at[m]] = heights[m]
	return out


func shore_at(x: float, z: float) -> float:
	if water != null and _water_ring.has_point(Vector2(x, z)):
		return water.shore_at(x, z)
	return super(x, z)


func base_height_at(x: float, z: float) -> float:
	var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	if not _grid.has_tile(c):
		return _dem_in(c, x, z)
	if not _border.has(c):
		return _tile_height(c, x, z)
	var r := _ramp_in(c, x, z)
	if r >= 1.0:
		return _dem_in(c, x, z)
	if r <= 0.0:
		return _tile_height(c, x, z)
	return lerpf(_tile_height(c, x, z), _dem_in(c, x, z), _smoothstep(r))


func _off_map_height(c: Vector2i, x: float, z: float) -> float:
	if water != null and _water_ring.has_point(Vector2(x, z)):
		return water.height_at(x, z)
	return _dem_in(c, x, z)


## The water's ground height `h` on map tile `c`, blended into the DEM field towards an off-map
## neighbour on a border tile.
func _water_height(c: Vector2i, x: float, z: float, h: float) -> float:
	if not _border.has(c) or _water_ring.has_point(Vector2(x, z)):
		return h
	var r := _ramp_in(c, x, z)
	if r <= 0.0:
		return h
	if r >= 1.0:
		return _dem_in(c, x, z)
	return lerpf(h, _dem_in(c, x, z), _smoothstep(r))


## The DEM field at (x, z): tile elevations linear between the three centres around the point.
func dem_height(x: float, z: float) -> float:
	return _dem_in(Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE), x, z)


## `dem_height` at (x, z) in its own hex `c` (the weights as `corners` gives them, computed in
## place: no Array).
func _dem_in(c: Vector2i, x: float, z: float) -> float:
	# Hex.to_world(c), rounded as its Vector3 rounds it.
	var center := Vector2(Hex.SIZE * Hex.SQRT3 * (c.x + c.y / 2.0), Hex.SIZE * 1.5 * c.y)
	var p := Vector2(x - center.x, z - center.y)
	var k := _wedge(p)
	if k >= 0:
		var o := k * 5
		var det := _wedges[o + 4]
		var u := maxf((p.x * _wedges[o + 3] - p.y * _wedges[o + 2]) / det, 0.0)
		var v := maxf((_wedges[o] * p.y - _wedges[o + 1] * p.x) / det, 0.0)
		# Deliberate: summed from 0.0 in this order, as `dem_height` summed over the `corners`
		# Array – bit for bit; do not simplify.
		var total := 0.0
		total += float(_elevations.get(c, 0.0)) * maxf(1.0 - u - v, 0.0)
		total += float(_elevations.get(c + Hex.DIRECTIONS[k], 0.0)) * u
		total += float(_elevations.get(c + Hex.DIRECTIONS[(k + 1) % 6], 0.0)) * v
		return total
	# No triangle (as `corners`): the own tile alone. The `* 0.0` terms and the order are
	# deliberate (bit-mimicry of the sum over `corners`' fallback [c, c, c, 1, 0, 0]); do not
	# simplify.
	var own := float(_elevations.get(c, 0.0))
	return 0.0 + own * 1.0 + own * 0.0 + own * 0.0


## The triangle `corners` picks for the offset `p` from the own tile's centre: the first k whose
## weights u, v are both >= -1e-9; -1 for none. Found from the angle of `p`; a point near the centre
## or within 1/1000 of a triangle's angle of its side (where the weights' tolerance could let two
## triangles hold it) tests every k in order, as `corners` does.
static func _wedge(p: Vector2) -> int:
	if absf(p.x) + absf(p.y) >= 1e-3:
		var f := (atan2(p.y, p.x) - _wedge_start) * _wedge_turn / (PI / 3.0)
		f = fposmod(f, 6.0)
		var k := floori(f)
		var frac := f - k
		if k <= 5 and frac > 1e-3 and frac < 1.0 - 1e-3:
			return k
	for k in 6:
		var o := k * 5
		var det := _wedges[o + 4]
		var u := (p.x * _wedges[o + 3] - p.y * _wedges[o + 2]) / det
		var v := (_wedges[o] * p.y - _wedges[o + 1] * p.x) / det
		if u >= -1e-9 and v >= -1e-9:
			return k
	return -1


static func _wedge_table() -> PackedFloat64Array:
	var table := PackedFloat64Array()
	for k in 6:
		var wa := Hex.to_world(Hex.DIRECTIONS[k], Hex.SIZE)
		var wb := Hex.to_world(Hex.DIRECTIONS[(k + 1) % 6], Hex.SIZE)
		var a := Vector2(wa.x, wa.z)
		var b := Vector2(wb.x, wb.z)
		table.append_array([a.x, a.y, b.x, b.y, a.x * b.y - a.y * b.x])
	return table


## Elevation of tile `c` in the DEM field: the virtual tile's off the map, the real metres on it
## (lakes at their level, like the drawn water), else the game elevation.
func tile_elevation(c: Vector2i) -> float:
	return _elevations.get(c, 0.0)


func _elevation_of(c: Vector2i) -> float:
	if _virtual.has(c):
		return _virtual[c]
	if not _grid.has_tile(c):
		return 0.0
	if _vertical.x != 0.0 and _grid.has_elevation_m(c):
		return _grid.elevation_m(c) * _vertical.x + _vertical.y
	return _grid.elevation(c)


## 0 where the map's own surface holds (every tile not on the border, a border tile's centre), up
## to 1 on the edge towards an off-map tile and off the map: the largest barycentric weight of an
## off-map corner over the weight of the point's own tile (equal on the cell's edge).
func edge_ramp(x: float, z: float) -> float:
	var own := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	if not _grid.has_tile(own):
		return 1.0
	if not _border.has(own):
		return 0.0
	return _ramp_in(own, x, z)


## `edge_ramp` at (x, z) in its own hex `c`, a border tile (the weights as `corners` gives them,
## computed in place as in `_dem_in`).
func _ramp_in(c: Vector2i, x: float, z: float) -> float:
	var center := Vector2(Hex.SIZE * Hex.SQRT3 * (c.x + c.y / 2.0), Hex.SIZE * 1.5 * c.y)
	var p := Vector2(x - center.x, z - center.y)
	var k := _wedge(p)
	if k >= 0:
		var o := k * 5
		var det := _wedges[o + 4]
		var u := maxf((p.x * _wedges[o + 3] - p.y * _wedges[o + 2]) / det, 0.0)
		var v := maxf((_wedges[o] * p.y - _wedges[o + 1] * p.x) / det, 0.0)
		var off := 0.0
		if not _grid.has_tile(c + Hex.DIRECTIONS[k]):
			off = maxf(off, u)
		if not _grid.has_tile(c + Hex.DIRECTIONS[(k + 1) % 6]):
			off = maxf(off, v)
		var mine := maxf(1.0 - u - v, 0.0)
		return 1.0 if mine <= off else off / mine
	# No triangle (as `corners`): the own tile alone, on the map.
	return 0.0


## The three tile centres around (x, z) and their barycentric weights: [own tile, neighbour a,
## neighbour b, weight own, weight a, weight b] (the triangle of the own tile's centre and the two
## neighbour centres the point lies between). MapRing.corners (TASK-226b: one triangulation for
## the drawn ring and the water's ring).
static func corners(x: float, z: float) -> Array:
	return MapRing.corners(x, z)
