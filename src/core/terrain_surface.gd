class_name TerrainSurface
extends RefCounted
## Pure "height at any world point" query over a HexGrid (hex size Hex.SIZE). Hand-made grids
## are flat per tile; grids with authored elevation (imported real terrain,
## HexGrid.authored_elevation) blend the elevations of the three tile centres around the point
## (smoothstep-weighted barycentric), which passes through every tile centre, flattens out around
## it and stays continuous across hex edges.
## A map with real water (TASK-223d) sets `water`: on its tiles the height is then the render
## heightfield shaped by the WaterNetwork (WaterTerrain) instead of the blend of tile centres.

## Height of the water plane; what units, overlays and picking sit on over water.
const WATER_SURFACE := 0.0
## Raycast: marching starts where the ray is at this height (nothing on the map is higher)...
const _RAY_START_HEIGHT := 3.0
## ...in steps of this length, for at most this distance, then refines the hit by bisection.
const _RAY_STEP := 0.25
const _RAY_MAX_DISTANCE := 120.0
const _RAY_BISECTION_STEPS := 8

## World offsets (XZ) of the neighbour centres in Hex.DIRECTIONS order (consecutive ones 60° apart).
static var _neighbour_offsets: Array[Vector2] = []

## The ground shaped by the real water (WaterTerrain), set once before the surface is queried
## from threads; null = the tile blend without channels or lake shores.
var water: WaterTerrain

var _grid: HexGrid


func _init(grid: HexGrid) -> void:
	_grid = grid


func height_at(x: float, z: float) -> float:
	if water != null and _on_map(x, z):
		return water.height_at(x, z)
	return base_height_at(x, z)


## Height of a mesh vertex at (x, z) whose neighbours lie `step` world units away: the surface
## height, with the channel of a river carved in where the mesh is coarser than the river
## (WaterTerrain.drawn_height_at). Only the drawn terrain uses it.
func drawn_height_at(x: float, z: float, step: float) -> float:
	if water != null and _on_map(x, z):
		return water.drawn_height_at(x, z, step)
	return base_height_at(x, z)


## `drawn_height_at(xs[k], zs[k], step)` at every point, bit for bit, in one call (TASK-278): the
## points on the map are one WaterTerrain.drawn_heights batch. A point's value does not depend on
## the others. Pure, thread-safe.
func drawn_heights_at(
	xs: PackedFloat64Array, zs: PackedFloat64Array, step: float
) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(xs.size())
	if water == null:
		for k in xs.size():
			out[k] = drawn_height_at(xs[k], zs[k], step)
		return out
	var wx := PackedFloat64Array()
	var wz := PackedFloat64Array()
	var at := PackedInt32Array()
	var tiles: Array[Vector2i] = []
	for k in xs.size():
		var c := Hex.from_world(Vector3(xs[k], 0.0, zs[k]), Hex.SIZE)
		if _grid.has_tile(c):
			wx.append(xs[k])
			wz.append(zs[k])
			at.append(k)
			tiles.append(c)
		else:
			out[k] = _off_map_height(c, xs[k], zs[k])
	var heights := water.drawn_heights(wx, wz, step)
	for m in at.size():
		out[at[m]] = _water_height(tiles[m], wx[m], wz[m], heights[m])
	return out


## Share 0..1 of wet shore at (x, z) (WaterTerrain.shore_at); 0 without real water.
func shore_at(x: float, z: float) -> float:
	if water == null or not _on_map(x, z):
		return 0.0
	return water.shore_at(x, z)


func _on_map(x: float, z: float) -> bool:
	return _grid.has_tile(Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE))


## Height of the ground before the water shapes it: the blend of the tile centres (authored
## elevation) or the tile's own elevation; 0 off the map.
func base_height_at(x: float, z: float) -> float:
	var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	if not _grid.has_tile(c):
		return 0.0
	return _tile_height(c, x, z)


## `base_height_at` (x, z) inside map tile `c`.
func _tile_height(c: Vector2i, x: float, z: float) -> float:
	if _grid.authored_elevation:
		return _authored_height(c, x, z)
	return _grid.elevation(c)


## Fills the shared neighbour-offset array (used by authored-elevation surfaces) once.
static func _fill_neighbour_offsets() -> void:
	if not _neighbour_offsets.is_empty():
		return
	for d in Hex.DIRECTIONS:
		var w := Hex.to_world(d, Hex.SIZE)
		_neighbour_offsets.append(Vector2(w.x, w.z))


## Fills the per-tile cache `height_at` builds lazily, so that later calls only read – needed
## before the surface is queried from several threads. Changes no height.
func prime() -> void:
	_fill_neighbour_offsets()


## Height that units, overlays and picking sit on: never below the water surface (the water plane,
## and the river or lake surface of the real water).
func ground_height(x: float, z: float) -> float:
	if water == null:
		return maxf(height_at(x, z), WATER_SURFACE)
	var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	var h: float
	var level: float
	if _grid.has_tile(c):
		# The height and the dryness in one pass (TASK-275q): only a wet point asks the network.
		var p := Vector2(x, z) * water.metres_per_unit
		var shaped := water.height_and_dry(p)
		h = maxf(_water_height(c, x, z, water.to_world_y(shaped.x)), WATER_SURFACE)
		if shaped.y > 0.0:
			return h
		level = water.network_level(p)
	else:
		h = maxf(_off_map_height(c, x, z), WATER_SURFACE)
		level = water.water_level_at(x, z)
	return h if is_nan(level) else maxf(h, level)


## `height_at` (x, z) on map tile `c` from the water's ground height `h` there.
func _water_height(_c: Vector2i, _x: float, _z: float, h: float) -> float:
	return h


## `base_height_at` (x, z) off the map, `c` its hex.
func _off_map_height(_c: Vector2i, _x: float, _z: float) -> float:
	return 0.0


## First point where the ray from `origin` along `direction` (need not be normalised)
## meets `ground_height`, or null if it points up/sideways or misses within the range.
## Port of the design's pickGround (docs/design/v1/game_screen.scene.js).
func raycast(origin: Vector3, direction: Vector3) -> Variant:
	if direction.y >= 0.0:
		return null
	var d := direction.normalized()
	var t0 := maxf(0.0, (origin.y - _RAY_START_HEIGHT) / -d.y)
	var prev := t0
	var t := t0
	while t < t0 + _RAY_MAX_DISTANCE:
		if _is_below_ground(origin + d * t):
			var a := prev
			var b := t
			for i in _RAY_BISECTION_STEPS:
				var m := (a + b) * 0.5
				if _is_below_ground(origin + d * m):
					b = m
				else:
					a = m
			return origin + d * b
		prev = t
		t += _RAY_STEP
	return null


func _is_below_ground(p: Vector3) -> bool:
	return p.y <= ground_height(p.x, p.z)


## Authored elevation at (x, z) inside tile c: the triangle of c's centre and the two neighbour
## centres around the point, weighted by smoothstep of the barycentric weights. Off-map neighbours
## count with c's elevation, so the map edge stays level.
func _authored_height(c: Vector2i, x: float, z: float) -> float:
	_fill_neighbour_offsets()
	var center := Hex.to_world(c, Hex.SIZE)
	var p := Vector2(x - center.x, z - center.z)
	var own := _grid.elevation(c)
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
		var w0 := _smoothstep(maxf(1.0 - u - v, 0.0))
		var wa := _smoothstep(u)
		var wb := _smoothstep(v)
		var ha := _elevation_or(c + Hex.DIRECTIONS[k], own)
		var hb := _elevation_or(c + Hex.DIRECTIONS[(k + 1) % 6], own)
		return (w0 * own + wa * ha + wb * hb) / (w0 + wa + wb)
	return own


func _elevation_or(c: Vector2i, fallback: float) -> float:
	return _grid.elevation(c) if _grid.has_tile(c) else fallback


static func _smoothstep(w: float) -> float:
	return w * w * (3.0 - 2.0 * w)
