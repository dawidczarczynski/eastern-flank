class_name TerrainSurface
extends RefCounted
## Pure "height at any world point" query over a HexGrid (hex size TerrainField.HEX_SIZE).
## On generated maps it follows the continuous TerrainField, corrected near the centre of
## tiles whose elevation differs from the field (forced tiles), so the surface stays
## continuous across hex edges. Hand-made grids without a field are flat per tile; grids with
## authored elevation (imported real terrain, HexGrid.authored_elevation) blend the elevations of
## the three tile centres around the point (smoothstep-weighted barycentric), which passes through
## every tile centre, flattens out around it and stays continuous across hex edges.
## Water tiles dig their correction wider, past their edges (the lower surface wins), so
## adjacent forced water tiles join into one channel instead of separate pits.
## A map with real water (TASK-223d) sets `water`: on its tiles the height is then the render
## heightfield shaped by the WaterNetwork (WaterTerrain) instead of the blend of tile centres.

## Height of the water plane; what units, overlays and picking sit on over water.
const WATER_SURFACE := 0.0
## Full correction within this distance of a tile centre...
const _CORRECTION_FULL := 0.35
## ...fading to none at this distance (below the hex inradius 0.866).
const _CORRECTION_NONE := 0.8
## Water tiles: full correction within this distance, none beyond this one (past the
## hex edge at 0.866, so the neighbouring tiles' sides of a shared edge dip as well).
const _WATER_CORRECTION_FULL := 0.5
const _WATER_CORRECTION_NONE := 1.4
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
## Vector2i -> float (field height at the tile centre). Not invalidated: assumes
## grid.field is not replaced after this surface is created.
var _center_heights: Dictionary = {}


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


## Share 0..1 of wet shore at (x, z) (WaterTerrain.shore_at); 0 without real water.
func shore_at(x: float, z: float) -> float:
	if water == null or not _on_map(x, z):
		return 0.0
	return water.shore_at(x, z)


func _on_map(x: float, z: float) -> bool:
	return _grid.has_tile(Hex.from_world(Vector3(x, 0.0, z), TerrainField.HEX_SIZE))


## Height of the ground before the water shapes it: the blend of the tile centres (the generated
## field on generated maps).
func base_height_at(x: float, z: float) -> float:
	var c := Hex.from_world(Vector3(x, 0.0, z), TerrainField.HEX_SIZE)
	var on_map := _grid.has_tile(c)
	if _grid.field == null:
		if not on_map:
			return 0.0
		if _grid.authored_elevation:
			return _authored_height(c, x, z)
		return _grid.elevation(c)
	var raw := _grid.field.height(x, z)
	if not on_map:
		return raw
	var h := raw
	if _grid.get_terrain(c) != Terrain.Type.WATER:
		h += _correction(c, x, z, _CORRECTION_NONE, _CORRECTION_FULL)
	for t: Vector2i in [c] + Hex.neighbors(c):
		if _grid.has_tile(t) and _grid.get_terrain(t) == Terrain.Type.WATER:
			var water := _correction(t, x, z, _WATER_CORRECTION_NONE, _WATER_CORRECTION_FULL)
			if water < 0.0:  # water only digs, it never undoes another tile's raise
				h = minf(h, raw + water)
	return h


## Fills the shared neighbour-offset array (used by authored-elevation surfaces) once.
static func _fill_neighbour_offsets() -> void:
	if not _neighbour_offsets.is_empty():
		return
	for d in Hex.DIRECTIONS:
		var w := Hex.to_world(d, TerrainField.HEX_SIZE)
		_neighbour_offsets.append(Vector2(w.x, w.z))


## Fills the per-tile cache `height_at` builds lazily, so that later calls only read – needed
## before the surface is queried from several threads. Changes no height.
func prime() -> void:
	_fill_neighbour_offsets()
	if _grid.field == null:
		return
	for c in _grid.coords():
		_center_height(c, Hex.to_world(c, TerrainField.HEX_SIZE))


## Height that units, overlays and picking sit on: never below the water surface (the water plane,
## and the river or lake surface of the real water).
func ground_height(x: float, z: float) -> float:
	var h := maxf(height_at(x, z), WATER_SURFACE)
	if water == null:
		return h
	var level := water.water_level_at(x, z)
	return h if is_nan(level) else maxf(h, level)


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


## Tile c's correction at (x, z): the gap between its elevation and the field at its centre,
## fading from full within `full` of the centre to none at `none`.
func _correction(c: Vector2i, x: float, z: float, none: float, full: float) -> float:
	var center := Hex.to_world(c, TerrainField.HEX_SIZE)
	var w := TerrainNoise.smooth(none, full, Vector2(x - center.x, z - center.z).length())
	if w == 0.0:
		return 0.0
	return w * (_grid.elevation(c) - _center_height(c, center))


func _center_height(c: Vector2i, center: Vector3) -> float:
	if not _center_heights.has(c):
		_center_heights[c] = _grid.field.height(center.x, center.z)
	return _center_heights[c]


## Authored elevation at (x, z) inside tile c: the triangle of c's centre and the two neighbour
## centres around the point, weighted by smoothstep of the barycentric weights. Off-map neighbours
## count with c's elevation, so the map edge stays level.
func _authored_height(c: Vector2i, x: float, z: float) -> float:
	_fill_neighbour_offsets()
	var center := Hex.to_world(c, TerrainField.HEX_SIZE)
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
