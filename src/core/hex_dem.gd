class_name HexDem
extends RefCounted
## Real ground height in metres at any point of a HexGrid with real metres per tile
## (`HexGrid.elevation_m`, e.g. a TacticalLayer cut), for WaterNetwork's DEM sampler (TASK-223c).
## Linear over the triangle of the three nearest tile centres, so it is continuous; a point off the
## grid reads the nearest edge tile (its offset column / row clamped to the grid), so water drawn a
## little beyond a cut gets the height of the cut's edge, not 0. Points are metres in the grid's
## world frame (x east, z south, tile (0, 0) at the origin); `metres_per_unit` is the size of one
## world unit.

var _grid: HexGrid
var _metres_per_unit: float
## Offset (column, row) bounds of the tiles with a height.
var _low := Vector2i(1 << 30, 1 << 30)
var _high := Vector2i(-(1 << 30), -(1 << 30))


func _init(grid: HexGrid, metres_per_unit: float) -> void:
	_grid = grid
	_metres_per_unit = metres_per_unit
	for c in grid.coords():
		if grid.has_elevation_m(c):
			var o := MapGenerator.axial_to_offset(c)
			_low = Vector2i(mini(_low.x, o.x), mini(_low.y, o.y))
			_high = Vector2i(maxi(_high.x, o.x), maxi(_high.y, o.y))


## Height in metres at `p` (metres).
func height_at(p: Vector2) -> float:
	var size := TerrainField.HEX_SIZE
	var w := p / _metres_per_unit
	var c := Hex.from_world(Vector3(w.x, 0.0, w.y), size)
	var h0 := _height(c, NAN)
	if is_nan(h0):
		return _edge_height(c)
	var c3 := Hex.to_world(c, size)
	var v := w - Vector2(c3.x, c3.z)
	if v.length_squared() < 1e-12:
		return h0
	# Directions are 60 degrees apart and consecutive: find the sector of `v`.
	var best := 0
	var best_dot := -INF
	for k in Hex.DIRECTIONS.size():
		var d3 := Hex.to_world(c + Hex.DIRECTIONS[k], size) - c3
		var d := Vector2(d3.x, d3.z)
		var dot := v.dot(d.normalized())
		if dot > best_dot:
			best_dot = dot
			best = k
	var a3 := Hex.to_world(c + Hex.DIRECTIONS[best], size) - c3
	var a := Vector2(a3.x, a3.z)
	var other := (best + 1) % 6 if a.cross(v) >= 0.0 else (best + 5) % 6
	var b3 := Hex.to_world(c + Hex.DIRECTIONS[other], size) - c3
	var b := Vector2(b3.x, b3.z)
	var det := a.cross(b)
	if absf(det) < 1e-12:
		return h0
	var s := v.cross(b) / det
	var t := a.cross(v) / det
	var ha := _height(c + Hex.DIRECTIONS[best], h0)
	var hb := _height(c + Hex.DIRECTIONS[other], h0)
	return h0 + (ha - h0) * s + (hb - h0) * t


## Height of the grid tile nearest to the off-grid tile `c` (0 for an empty grid).
func _edge_height(c: Vector2i) -> float:
	if _low.x > _high.x:
		return 0.0
	var o := MapGenerator.axial_to_offset(c).clamp(_low, _high)
	return _height(MapGenerator.offset_to_axial(o.x, o.y), 0.0)


func _height(c: Vector2i, fallback: float) -> float:
	if _grid.has_tile(c) and _grid.has_elevation_m(c):
		return _grid.elevation_m(c)
	return fallback
