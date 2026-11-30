class_name RingSurface
extends TerrainSurface
## The drawn surface of an authored map under the `true` VisualScale preset (TASK-204): the map's
## TerrainSurface inside, continued past the map's edge by a DEM field instead of dropping to 0, so
## the border is no raised step of hexes. The DEM field interpolates the tile elevations linearly
## between the three tile centres around a point (a triangulated DEM: no plateau, no hex outline),
## using the virtual off-map tiles of `virtual` (the theatre layer's real DEM, TheatreMargin, or the
## nearest map tile where the layer has none). Inside a border tile the surface blends from the
## map's own surface at its centre to the DEM field at its edge towards the off-map tiles
## (`edge_ramp`), off the map it is the DEM field: continuous everywhere, and the map's interior
## (rivers, lakes, TASK-223d) is untouched. View-only: no rule reads TerrainSurface.

## Off-map axial tile -> game elevation, and the subset that comes from a real DEM.
var _virtual: Dictionary = {}
var _real: Dictionary = {}
## On-map tiles with an off-map neighbour.
var _border: Dictionary = {}
## Metres -> game elevation of the map (WaterTerrain.vertical_of), x = 0 when it has no metres.
var _vertical := Vector2.ZERO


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


## The off-map tiles (axial) whose centres lie within `rect` grown by two hexes, each with the
## elevation of its nearest map tile (the edge clamp, where no DEM is known).
static func edge_clamp(grid: HexGrid, rect: Rect2) -> Dictionary:
	var result := {}
	# The map's offset bounds: a rectangular map's nearest tile is the clamped one (the ring
	# search from there only for maps of another shape).
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	for c in grid.coords():
		var o := MapGenerator.axial_to_offset(c)
		low = low.min(o)
		high = high.max(o)
	var span := high - low + Vector2i.ONE
	var rectangular := span.x * span.y == grid.coords().size()
	for c in off_map_tiles(grid, rect):
		var nearest := c
		if rectangular:
			var o := MapGenerator.axial_to_offset(c).clamp(low, high)
			nearest = MapGenerator.offset_to_axial(o.x, o.y)
		else:
			nearest = nearest_tile(grid, c)
		result[c] = grid.elevation(nearest)
	return result


## The ring surface of `grid` over the off-map tiles within `outer`: the theatre layer's real DEM
## (`theatre`, on maps with real metres) where it has one, the nearest map tile elsewhere. Pure (a
## worker thread may make it while nothing else reads the theatre's layer).
static func of_map(grid: HexGrid, outer: Rect2, theatre: TheatreMargin) -> RingSurface:
	var virtual := edge_clamp(grid, outer)
	var real := {}
	if theatre != null and WaterTerrain._has_metres(grid):
		var vertical := WaterTerrain.vertical_of(grid, MapScale.metres_per_unit)
		for c: Vector2i in virtual:
			var w := Hex.to_world(c, TerrainField.HEX_SIZE)
			var metres := theatre.metres_at(w.x, w.z)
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


func height_at(x: float, z: float) -> float:
	if water != null and _on_map(x, z):
		return _blend(x, z, water.height_at(x, z))
	return base_height_at(x, z)


func drawn_height_at(x: float, z: float, step: float) -> float:
	if water != null and _on_map(x, z):
		return _blend(x, z, water.drawn_height_at(x, z, step))
	return base_height_at(x, z)


func base_height_at(x: float, z: float) -> float:
	var r := edge_ramp(x, z)
	if r >= 1.0:
		return dem_height(x, z)
	if r <= 0.0:
		return super.base_height_at(x, z)
	return lerpf(super.base_height_at(x, z), dem_height(x, z), _smoothstep(r))


func _blend(x: float, z: float, h: float) -> float:
	var r := edge_ramp(x, z)
	if r <= 0.0:
		return h
	if r >= 1.0:
		return dem_height(x, z)
	return lerpf(h, dem_height(x, z), _smoothstep(r))


## The DEM field at (x, z): tile elevations linear between the three centres around the point.
func dem_height(x: float, z: float) -> float:
	var corners := corners(x, z)
	var total := 0.0
	for k in 3:
		total += tile_elevation(corners[k]) * float(corners[k + 3])
	return total


## Elevation of tile `c` in the DEM field: the virtual tile's off the map, the real metres on it
## (lakes at their level, like the drawn water), else the game elevation.
func tile_elevation(c: Vector2i) -> float:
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
	var own := Hex.from_world(Vector3(x, 0.0, z), TerrainField.HEX_SIZE)
	if not _grid.has_tile(own):
		return 1.0
	if not _border.has(own):
		return 0.0
	var corners := corners(x, z)
	var off := 0.0
	for k in range(1, 3):
		if not _grid.has_tile(corners[k]):
			off = maxf(off, corners[k + 3])
	var mine: float = corners[3]
	return 1.0 if mine <= off else off / mine


## The three tile centres around (x, z) and their barycentric weights: [own tile, neighbour a,
## neighbour b, weight own, weight a, weight b] (the triangle of the own tile's centre and the two
## neighbour centres the point lies between).
static func corners(x: float, z: float) -> Array:
	_fill_neighbour_offsets()
	var c := Hex.from_world(Vector3(x, 0.0, z), TerrainField.HEX_SIZE)
	var center := Hex.to_world(c, TerrainField.HEX_SIZE)
	var p := Vector2(x - center.x, z - center.z)
	for k in 6:
		var a := _neighbour_offsets[k]
		var b := _neighbour_offsets[(k + 1) % 6]
		var det := a.x * b.y - a.y * b.x
		var u := (p.x * b.y - p.y * b.x) / det
		var v := (a.x * p.y - a.y * p.x) / det
		if u < -1e-9 or v < -1e-9:
			continue
		u = maxf(u, 0.0)
		v = maxf(v, 0.0)
		return [
			c, c + Hex.DIRECTIONS[k], c + Hex.DIRECTIONS[(k + 1) % 6], maxf(1.0 - u - v, 0.0), u, v
		]
	return [c, c, c, 1.0, 0.0, 0.0]
