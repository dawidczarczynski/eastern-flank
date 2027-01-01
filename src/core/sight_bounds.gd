class_name SightBounds
extends RefCounted
## Bounds of the ground height over blocks and cells of a battle map's land-cover raster
## (TASK-209): TacticalLineOfSight skips the exact height of a ray sample that the bounds already
## decide, so a ray costs a fraction and its answer stays the same. Built once per TacticalMap with
## a raster cover (TacticalMap.sight_bounds); read-only.
##
## The blended ground inside a hex lies between the lowest and the highest height of that hex and
## its neighbours (TerrainSurface: a weighted mean of three tile heights). A block takes the
## extremes of every hex whose bounding box touches it.
##
## Where the blocks do not decide, the exact height at the centre of the raster cell does more often
## (`learn`, computed on the first question about a cell and kept). Between three neighbouring
## tiles the heights are blended with the weights s(b) = b^2 (3 - 2b) / sum(s) of the barycentric b;
## the slope of that blend is at most 1.161 x (highest - lowest of the three) per hex size (the
## maximum over the triangle, found numerically; MAX_SLOPE rounds it up). That holds where every hex
## around has all its neighbours (at the map edge the blend jumps from hex to hex) and the grid is
## blended at all (authored elevation).

## With the native library (addons/ef_native) the rays run there (`native`, TASK-292): it needs the
## block heights only, and nothing is learned.

const _NATIVE_CLASS := &"NativeSight"
## A block is 2 ^ BLOCK_SHIFT raster cells wide.
const BLOCK_SHIFT := 2
## Slack in metres against rounding, and metres added around a hex when it is stamped.
const _HEIGHT_SLACK_M := 0.05
const _EDGE_SLACK_M := 1.0
## Steepest slope of the blended ground, as a share of the height range per hex size.
const MAX_SLOPE := 1.2

## The rays run in the native library when it is there; false: always in GDScript.
static var use_native := true

## NativeSight holding these bounds and heights, or null without the library. It only answers, so
## copies share it.
var native: RefCounted
## Raster geometry of the cover (LandCover.origin / cell_size in world units) and the map scale.
var metres_per_unit := 1.0
var origin := Vector2.ZERO
var cell_size := 1.0
var columns := 0
var rows := 0
## Obstacle height in metres (TacticalMap.obstacle_m_of) of every raster cell's kind, by kind.
var obstacle_m := PackedFloat64Array()
var cells := PackedByteArray()
## Blocks per row and, per block, the highest the ground can be in metres; -INF off the map.
var block_columns := 0
var high := PackedFloat32Array()
## Per raster cell: bounds of the ground plus what stands on it, once `learn` was asked; INF / -INF
## before.
var cell_top := PackedFloat32Array()
var cell_bottom := PackedFloat32Array()
## Per block: metres the ground can differ from the height at a cell's centre inside that cell; INF
## where nothing is known.
var _swing := PackedFloat32Array()
var _surface: TerrainSurface
## Per block: the lowest the ground can be in metres; INF off the map.
var _low := PackedFloat32Array()


## The bounds for `heights` (a grid whose elevations are metres, `surface` the surface over it)
## under the raster `cover`.
static func build(
	heights: HexGrid, surface: TerrainSurface, cover: LandCover, metres_per_unit: float
) -> SightBounds:
	var b := SightBounds.new()
	b._surface = surface
	b.metres_per_unit = metres_per_unit
	b.origin = cover.origin
	b.cell_size = cover.cell_size
	b.columns = cover.width
	b.rows = cover.height
	b.cells = cover.cells()
	for kind in LandCover.KIND_COUNT:
		b.obstacle_m.append(TacticalMap.obstacle_m_of(kind))
	b.block_columns = ((b.columns - 1) >> BLOCK_SHIFT) + 1
	var count := b.block_columns * (((b.rows - 1) >> BLOCK_SHIFT) + 1)
	b.high.resize(count)
	b.high.fill(-INF)
	b._low.resize(count)
	b._low.fill(INF)
	b._swing.resize(count)
	b.cell_top.resize(b.cells.size())
	b.cell_top.fill(INF)
	b.cell_bottom.resize(b.cells.size())
	b.cell_bottom.fill(-INF)
	for c in heights.coords():
		b._stamp(heights, c)
	# Over half a cell's diagonal and a little more.
	var slope := MAX_SLOPE / Hex.SIZE * b.cell_size * 0.51 * sqrt(2.0)
	for i in count:
		if b._low[i] == INF:
			b._swing[i] = INF
		elif b._swing[i] != INF:
			b._swing[i] = (b.high[i] - b._low[i]) * slope + _HEIGHT_SLACK_M
	b.native = b._make_native(heights)
	return b


func _make_native(heights: HexGrid) -> RefCounted:
	if not ClassDB.class_exists(_NATIVE_CLASS):
		return null
	var hexes := Rect2i()
	for c in heights.coords():
		hexes = Rect2i(c, Vector2i.ONE) if hexes.size == Vector2i.ZERO else hexes.expand(c)
		hexes = hexes.expand(c + Vector2i.ONE)
	var metres := PackedFloat64Array()
	metres.resize(hexes.size.x * hexes.size.y)
	metres.fill(NAN)
	for c in heights.coords():
		var at := c - hexes.position
		metres[at.y * hexes.size.x + at.x] = heights.elevation(c)
	var made: RefCounted = ClassDB.instantiate(_NATIVE_CLASS)
	made.call(&"set_ground", hexes, metres, heights.authored_elevation, metres_per_unit)
	made.call(&"set_cover", Vector2i(columns, rows), origin, cell_size, cells, obstacle_m)
	made.call(&"set_blocks", BLOCK_SHIFT, block_columns, high)
	var clear := TacticalLineOfSight.ENDPOINT_CLEAR_M + TacticalLineOfSight.EPSILON_M
	made.call(&"set_rule", TacticalLineOfSight.SAMPLE_STEP_M, clear)
	return made


## The same bounds with their own learned cells: rays of another thread may use the copy while this
## one goes on learning.
func copy() -> SightBounds:
	var b := SightBounds.new()
	b._surface = _surface
	b.metres_per_unit = metres_per_unit
	b.origin = origin
	b.cell_size = cell_size
	b.columns = columns
	b.rows = rows
	b.obstacle_m = obstacle_m
	b.cells = cells
	b.block_columns = block_columns
	b.high = high
	b._low = _low
	b._swing = _swing
	b.cell_top = cell_top.duplicate()
	b.cell_bottom = cell_bottom.duplicate()
	b.native = native
	return b


## Works out cell_top / cell_bottom of raster cell (i, j) of `block`; false where nothing more can
## be known (is_inner; the outermost cells also answer for points beyond the raster).
func learn(i: int, j: int, block: int) -> bool:
	if not is_inner(block) or i == 0 or j == 0 or i == columns - 1 or j == rows - 1:
		return false
	var cell := j * columns + i
	var ground := ground_at(origin.x + i * cell_size, origin.y + j * cell_size)
	var top := ground + obstacle_m[cells[cell]]
	cell_top[cell] = top + _swing[block]
	cell_bottom[cell] = top - _swing[block]
	return true


## Exact ground height in metres at world (x, z) of an inner block (`is_inner`).
func ground_at(x: float, z: float) -> float:
	return _surface.base_height_at(x, z)


## Whether every hex around `block` has all its neighbours: all of it is on the map.
func is_inner(block: int) -> bool:
	return _swing[block] != INF


func _stamp(heights: HexGrid, c: Vector2i) -> void:
	var top := heights.elevation(c)
	var bottom := top
	var whole := heights.authored_elevation
	for n in Hex.neighbors(c):
		if heights.has_tile(n):
			var h := heights.elevation(n)
			top = maxf(top, h)
			bottom = minf(bottom, h)
		else:
			whole = false
	var centre := Hex.to_world(c, Hex.SIZE)
	var slack := _EDGE_SLACK_M / metres_per_unit
	var half_x := Hex.SQRT3 * 0.5 * Hex.SIZE + slack
	var half_z := Hex.SIZE + slack
	var x0 := _column(centre.x - half_x) >> BLOCK_SHIFT
	var x1 := _column(centre.x + half_x) >> BLOCK_SHIFT
	var y0 := _row(centre.z - half_z) >> BLOCK_SHIFT
	var y1 := _row(centre.z + half_z) >> BLOCK_SHIFT
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var i := y * block_columns + x
			high[i] = maxf(high[i], top + _HEIGHT_SLACK_M)
			_low[i] = minf(_low[i], bottom - _HEIGHT_SLACK_M)
			if not whole:
				_swing[i] = INF


## Raster column / row of a world coordinate, as LandCover.class_at finds it.
func _column(x: float) -> int:
	return clampi(floori((x - origin.x) / cell_size + 0.5), 0, columns - 1)


func _row(z: float) -> int:
	return clampi(floori((z - origin.y) / cell_size + 0.5), 0, rows - 1)
