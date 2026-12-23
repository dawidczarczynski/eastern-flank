# gdlint: disable=max-file-lines
class_name WaterTerrain
extends RefCounted
## The ground shaped by the water (TASK-223d, ADR 0034 decisions 2, 3): the render heightfield
## (RenderHeightfield, the DEM at 25 m) conditioned by the WaterNetwork built on it – water first,
## terrain second. Replaces the stop-gap RiverChannel. Pure, deterministic and read-only after
## `build`, so worker threads may query it. Points and heights are metres (the grid's world frame
## times `metres_per_unit`); `height_at` / `water_level_at` / `shore_at` take world units and give
## the drawn height (`to_world_y`).
##
## River cross-section at distance `d` from the line of a reach whose water is `2 hw` wide with
## the surface `S` and the bed depth `D` there (WaterNetwork.Reach): the bed `S - D` is flat over
## the middle `bed_flat_share` of the water and rises to `S` exactly at the water edge; beyond it
## each bank climbs with its steepness `k` to its height `H` (at least `min_bank_m`) – a cut bank on
## the outer side of a bend is steep (WaterNetworkSettings.cut_bank_steepness, >= 35 degrees) –
## then blends into the DEM over `fade_m`. On the inner side of a bend the ground beyond the low
## bank is a floodplain at most `floodplain_max_m` above `S`, `floodplain_width(2 hw)` wide.
## Lakes and ponds (and river areas, at the surface of their nearest reach) have their bed at the
## level minus a shore profile (`lake_shore_slope` down to `lake_max_depth_m`) and a low bank
## around; the global water plane plays no part. Where several pieces of water overlap the deepest
## bed wins; on land the nearest water edge shapes the ground.

## Per reach segment: ax, az, bx, bz, then per end (a, b) S, hw, D, Hl, kl, Hr, kr, inner_l,
## inner_r, F; then the reach of its influence (metres from the line).
const _END := 10
const STRIDE := 4 + 2 * _END + 1
## Floats per shore edge.
const _EDGE := 9
## The heightfield and the indices cover the source bounds and this much around (the water of a
## cut is gathered 500 m around it, Scenario.WATER_MARGIN_M), metres.
const AREA_MARGIN_M := 650.0
## The heightfield is built over the source bounds and this much around (the tiles reach half a
## tile past their centres); beyond, the network reads the unsmoothed DEM. Metres.
const PRIME_MARGIN_M := 160.0
## A river area takes the surface of the nearest reach within this distance, metres.
const _AREA_REACH_M := 400.0
## The pull of the ground towards a lake's rim (TASK-247) is measured every this many heightfield
## cells, and the wide shore index it uses has cells this many times the shore cell.
const PULL_STRIDE := 2
## Beside a river a lake's lower bank never goes below the river's water within RIVER_FLOOR_M.x
## metres of it, fading out by RIVER_FLOOR_M.y (TASK-247; the validator probes 1.5 m out).
const RIVER_FLOOR_M := Vector2(2.0, 10.0)
## `water_level_at` leaves a point this close to a channel's edge to the network (metres).
const DRY_MARGIN_M := 0.05
## Cell of the dry raster (`_dry_cells`, TASK-275q), metres.
const DRY_CELL_M := 10.0
## Values of `_dry_cells`.
const DRY_CELL := 1
const DEM_CELL := 2
## A carve fade up to this (metres; the near mesh's is 9 m) reads the carve raster (TASK-278).
const CARVE_FREE_M := 10.0
## Slack of the dry raster and the tight segment index against float rounding, metres.
const _INDEX_SLACK_M := 0.25
## Rows of the pull's lattice per part of a WorkSplit (TASK-303).
const _PULL_BAND := 12

var network: WaterNetwork
var heightfield: RenderHeightfield
var settings: WaterTerrainSettings
var metres_per_unit := 1.0
## Drawn height = metres * vertical.x + vertical.y (the grid's own relief scale).
var vertical := Vector2(1.0, 0.0)
## The rectangle (metres) the heightfield and the indices cover.
var area := Rect2()

var _seg := PackedFloat32Array()
## Segment index: the segments of cell c are _seg_list[_seg_start[c] .. _seg_start[c + 1]].
var _seg_start := PackedInt32Array()
var _seg_list := PackedInt32Array()
var _seg_dims := Vector2i.ZERO
## The tight segment index (TASK-275q): per reach cell only the segments whose zone reaches into
## the cell, in `_seg_list`'s order – all `_shape` and `_dry` walk. `_seg_list` (every cell the
## zone's box touches) stays for `drawn_height_at` and `_nearest_surface`.
var _zone_start := PackedInt32Array()
var _zone_list := PackedInt32Array()
## Shore edges (`_edges`): ax, az, bx, bz, body, then the unit water-side normals of the edge
## before and the edge after (at the shared vertices).
var _edges := PackedFloat32Array()
## The same edges as `_shore_distances_at` walks them (TASK-303): the start, the edge vector, its
## squared length, and the number after the last edge of the edge's body.
var _edge_a := PackedVector2Array()
var _edge_ab := PackedVector2Array()
var _edge_len2 := PackedFloat32Array()
var _edge_end := PackedInt32Array()
var _edge_start := PackedInt32Array()
var _edge_list := PackedInt32Array()
## Per shore cell without edges: body index + 1 when its centre lies in that water body, else 0.
var _inside := PackedInt32Array()
var _shore_dims := Vector2i.ZERO
var _shore_cell := 25.0
var _band := 50.0
## Per body: the run (metres past the bank top) over which it pulls the DEM towards its rim, and
## the distance from its shoreline within which it does (TASK-247, `_pull_heightfield`).
var _fades := PackedFloat32Array()
var _bands := PackedFloat32Array()
## River areas: the surface of the nearest reach at the shore cell corners ((dims + 1)^2, NAN where
## no river area is near), bilinear in between.
var _area_levels := PackedFloat32Array()
## The dry raster (TASK-275q), per cell of DRY_CELL_M over `area`: DEM_CELL where no reach
## segment's zone, shore band or water body reaches the cell (the ground is the DEM and `_dry` is
## true: the queries skip the shaping), DRY_CELL where only the zones do (`_dry` is true: no water
## level), 0 elsewhere. Built with the indices, read-only afterwards.
var _dry_cells := PackedByteArray()
var _dry_dims := Vector2i.ZERO
## The smallest zone reach of any segment beyond its widest half width (metres): a carve fade up
## to it never reaches a DEM cell (TASK-278, `drawn_height_at`).
var _carve_margin := INF
## The carve raster (WaterCells.carve_raster for CARVE_FREE_M) on the dry raster's cells.
var _carve_cells := PackedByteArray()


## The conditioned terrain of `grid` (tiles with `elevation_m`, `HexGrid.water()`); null when the
## grid has no real heights or no water. One world unit = `metres_per_unit`.
static func for_grid(
	grid: HexGrid,
	metres_per_unit: float,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null,
	split: WorkSplit = null
) -> WaterTerrain:
	var water := grid.water() if grid != null else null
	if water == null or water.problem() != "" or not _has_metres(grid):
		return null
	return build(grid, water, metres_per_unit, settings, net_settings, split)


## The terrain of `grid` over the map and its ring (TASK-226a, ADR 0034 / 0035): with a MapRing
## (`grid.ring()`) the heightfield reads the layer's real DEM past the map and the network is built
## from the ring's water; without one, `for_grid`. Thread safety: the first `grid.ring()` reads the
## theatre layer (no lock) – make it on the main thread first, or use `for_ring` on a worker.
static func for_grid_ring(grid: HexGrid, metres_per_unit: float) -> WaterTerrain:
	return for_ring(grid, grid.ring() if grid != null else null, metres_per_unit)


## `for_grid_ring` with the ring made beforehand on the main thread: reads no layer (a worker may
## run it). A null ring gives `for_grid`. `split`: see `from_field`.
static func for_ring(
	grid: HexGrid, ring: MapRing, metres_per_unit: float, split: WorkSplit = null
) -> WaterTerrain:
	var usable := ring != null and ring.water != null and ring.water.problem() == ""
	if grid == null or not usable or not _has_metres(grid):
		return for_grid(grid, metres_per_unit, null, null, split)
	var s := WaterTerrainSettings.shipped()
	var field := RenderHeightfield.new(grid, metres_per_unit, s, ring.heights)
	var relief := vertical_of(grid, metres_per_unit)
	return from_field(field, ring.water, metres_per_unit, relief, s, null, split)


static func build(
	grid: HexGrid,
	water: WaterGeometry,
	metres_per_unit: float,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null,
	split: WorkSplit = null
) -> WaterTerrain:
	var s := settings if settings != null else WaterTerrainSettings.shipped()
	var field := RenderHeightfield.new(grid, metres_per_unit, s)
	var relief := vertical_of(grid, metres_per_unit)
	return from_field(field, water, metres_per_unit, relief, s, net_settings, split)


## The conditioned terrain over `field` (its `bounds`, grown by AREA_MARGIN_M, are primed and
## indexed): the network of `water` is built on the field's heights. `vertical` maps metres to
## the drawn height (`to_world_y`). `split` (TASK-303) shares the long loops between threads: the
## result is the same bit for bit.
static func from_field(
	field: RenderHeightfield,
	water: WaterGeometry,
	metres_per_unit: float,
	vertical_scale: Vector2,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null,
	split: WorkSplit = null
) -> WaterTerrain:
	var parts := split if split != null else WorkSplit.new()
	var t := WaterTerrain.new()
	t.settings = settings if settings != null else WaterTerrainSettings.shipped()
	t.metres_per_unit = metres_per_unit
	t.vertical = vertical_scale
	t.heightfield = field
	t.area = field.bounds().grow(AREA_MARGIN_M)
	field.prime(field.bounds().grow(PRIME_MARGIN_M), parts)
	t.network = WaterNetwork.build(water, field.height_m, net_settings)
	# The first index serves the surfaces beside river areas only (`_nearest_surface`, TASK-303).
	if t._has_areas():
		t._index_reaches()
	t._fit_fades()
	if t._pull_heightfield(parts):
		# The rivers' surfaces and banks follow the pulled ground (a stream beside a pond in a
		# hollow runs down into it instead of standing on the old DEM above it).
		t.network = WaterNetwork.build(water, field.height_m, net_settings)
	t._index_reaches()
	t._index_shores(parts)
	t._dry_dims = WaterCells.grid_dims(t.area, DRY_CELL_M)
	t._dry_cells = WaterCells.dry_raster(t, _INDEX_SLACK_M, parts)
	t._carve_cells = WaterCells.carve_raster(t, CARVE_FREE_M, _INDEX_SLACK_M)
	return t


## The grid's relief scale: drawn height = metres * x + y, fitted on the lowest and highest land
## tile (both import paths map metres linearly to the drawn height; water tiles are not linear).
static func vertical_of(grid: HexGrid, metres_per_unit: float) -> Vector2:
	var low := Vector2(INF, 0.0)
	var high := Vector2(-INF, 0.0)
	for c in grid.coords():
		if not grid.has_elevation_m(c) or grid.get_terrain(c) == Terrain.Type.WATER:
			continue
		var m := grid.elevation_m(c)
		if m < low.x:
			low = Vector2(m, grid.elevation(c))
		if m > high.x:
			high = Vector2(m, grid.elevation(c))
	if low.x == INF:
		return Vector2(1.0 / metres_per_unit, 0.0)
	var scale := 1.5 / metres_per_unit
	if high.x - low.x > 1e-3:
		scale = (high.y - low.y) / (high.x - low.x)
	return Vector2(scale, low.y - low.x * scale)


static func _has_metres(grid: HexGrid) -> bool:
	for c in grid.coords():
		if grid.has_elevation_m(c):
			return true
	return false


# --- queries ----------------------------------------------------------------------------------


func to_world_y(metres: float) -> float:
	return metres * vertical.x + vertical.y


func to_metres(y: float) -> float:
	return (y - vertical.y) / vertical.x


## Drawn ground height at world (x, z).
func height_at(x: float, z: float) -> float:
	return to_world_y(height_m(Vector2(x, z) * metres_per_unit))


## The conditioned ground height in metres at `p` (metres, x) and whether `p` lies in no water
## (y = 1, as `_dry`; else 0), in one pass – what `ground_height` asks of every point.
func height_and_dry(p: Vector2) -> Vector2:
	if _dry_cell(p) == DEM_CELL:
		return Vector2(heightfield.height_m(p), 1.0)
	var s := _shape(p)
	return Vector2(s.x, s.z)


## Height of a vertex of the near terrain mesh at world (x, z) whose neighbours are `step_units`
## away (TASK-223e playtest 2): the ground height, but a vertex beside a river is lowered towards
## the river's surface (at most `carve_max_m`), fully within `carve_full_steps` and fading out at
## `carve_fade_steps` mesh steps from the water edge. A mesh coarser than the channel cannot hold
## it (a 3 m stream between vertices 4.5 m apart); with the vertices beside it in the trough the
## triangles across the stream lie at the water level, so the water drawn there sits in the ground
## instead of on the bank slope. A vertex in the water of a channel narrower than `bed_min_steps`
## mesh steps is lifted to the surface: its bed would pull a trough a mesh step wider than the
## water and the flat strip would hang over it. Used for the 4.5 m near mesh only (the far lattice
## stays as the ground is; the ground shader's tolerance scales with distance there); units,
## picking and the ground heights of the core are never carved.
func drawn_height_at(x: float, z: float, step_units: float) -> float:
	var p := Vector2(x, z) * metres_per_unit
	var fade := settings.carve_fade_steps * (step_units * metres_per_unit)
	var i := floori((p.x - area.position.x) / DRY_CELL_M)
	var j := floori((p.y - area.position.y) / DRY_CELL_M)
	var inside := i >= 0 and j >= 0 and i < _dry_dims.x and j < _dry_dims.y
	var cell := j * _dry_dims.x + i if inside else -1
	var h: float
	if cell >= 0 and _dry_cells[cell] == DEM_CELL:
		# Rounded as the shaping's result is (height_m). No segment's zone reaches a DEM cell, and
		# every zone reaches `_carve_margin` past the water: with the fade within it no segment
		# carves or lifts here (TASK-278), so the drawn height is the DEM.
		h = Vector2(heightfield.height_m(p), 0.0).x
		if fade <= _carve_margin:
			return to_world_y(h)
	else:
		h = _shape(p).x
	# A carve-free cell (no half width + CARVE_FREE_M reaches it): nothing is carved or lifted.
	if fade <= CARVE_FREE_M and cell >= 0 and _carve_cells[cell] == 1:
		return to_world_y(h)
	return WaterDrawn.carved(self, p, h, step_units)


## The drawn heights at the world points (xs[k], zs[k]), each `drawn_height_at(xs[k], zs[k],
## step_units)` bit for bit, in one call (TASK-278, WaterDrawn.heights). Pure, thread-safe.
func drawn_heights(
	xs: PackedFloat64Array, zs: PackedFloat64Array, step_units: float
) -> PackedFloat64Array:
	return WaterDrawn.heights(self, xs, zs, step_units)


## Drawn height of the water surface at world (x, z), NAN off the water.
func water_level_at(x: float, z: float) -> float:
	var p := Vector2(x, z) * metres_per_unit
	if _dry_cell(p) != 0 or _dry(p):
		return NAN
	return network_level(p)


## Drawn height of the network's water surface at `p` (metres; NAN off the water), what
## `water_level_at` gives where `_dry` is false.
func network_level(p: Vector2) -> float:
	var s := network.surface_at(p)
	return s if is_nan(s) else to_world_y(s)


## True when `p` (metres) lies in no water, read from the indices alone: its shore cell is not
## inside a lake, pond or river area and `p` lies on the land side of every shore edge indexed
## there, and no reach segment of its reach cell has `p` within its half width (with DRY_MARGIN_M to
## spare: the network decides the borderline). The road drape asks this of millions of points;
## the network's own query walks whole shores (WaterNetwork.body_at). False (ask the network) off
## the indexed area.
func _dry(p: Vector2) -> bool:
	var shore := _cell_index(p, _shore_cell, _shore_dims)
	var cell := _cell_index(p, settings.index_cell_m, _seg_dims)
	if shore < 0 or cell < 0:
		return false
	if _inside[shore] != 0:
		return false
	# A body that holds `p` has a shore edge within the band of `p` (else the cell's centre would
	# lie in it too), so its nearest edge here says on which side `p` is.
	if _edge_start[shore] != _edge_start[shore + 1]:
		var nearest := _shore_distances_at(shore, p)
		for i in range(1, nearest.size(), 2):
			if nearest[i] <= DRY_MARGIN_M:
				return false
	for k in range(_zone_start[cell], _zone_start[cell + 1]):
		var o := _zone_list[k] * STRIDE
		var a := Vector2(_seg[o], _seg[o + 1])
		var b := Vector2(_seg[o + 2], _seg[o + 3])
		var t := WaterGeom.project(p, a, b)
		var hw := lerpf(_seg[o + 5], _seg[o + 5 + _END], t)
		if a.lerp(b, t).distance_to(p) <= hw + DRY_MARGIN_M:
			return false
	return true


## Share 0..1 of wet shore at world (x, z): 1 under the water, fading up the bank to 0 at its top.
func shore_at(x: float, z: float) -> float:
	return _shape(Vector2(x, z) * metres_per_unit).y


## The DEM at `p` (metres) before the water shapes it.
func base_m(p: Vector2) -> float:
	return heightfield.height_m(p)


## The conditioned ground height in metres at `p` (metres).
func height_m(p: Vector2) -> float:
	if _dry_cell(p) == DEM_CELL:
		# Rounded as the shaping's result is (a Vector2 / Vector3 component).
		return Vector2(heightfield.height_m(p), 0.0).x
	return _shape(p).x


## The dry raster's value at `p` (metres; 0 off it).
func _dry_cell(p: Vector2) -> int:
	var i := floori((p.x - area.position.x) / DRY_CELL_M)
	var j := floori((p.y - area.position.y) / DRY_CELL_M)
	if i < 0 or j < 0 or i >= _dry_dims.x or j >= _dry_dims.y:
		return 0
	return _dry_cells[j * _dry_dims.x + i]


## The network as WaterValidator reads it, over this ground.
func to_sample() -> WaterSample:
	var mpu := metres_per_unit
	return network.to_sample(
		mpu, func(x: float, z: float) -> float: return height_m(Vector2(x, z) * mpu)
	)


## WaterValidator's violations over this ground within `clip` (metres, default the source bounds:
## the map). The whole network is checked, so a bank probe near the edge still sees the water
## beyond it; only what lies off the map is dropped (nothing is drawn from this ground there and
## the DEM is only the edge tiles repeated).
func validate(clip: Rect2 = Rect2()) -> Array[Dictionary]:
	var box := clip if clip.has_area() else heightfield.bounds()
	var kept: Array[Dictionary] = []
	for v in WaterValidator.check(to_sample()):
		if box.has_point(Vector2(v["position"]) * metres_per_unit):
			kept.append(v)
	return kept


## Bytes held by the heightfield and the indices (a rough count of the packed data).
func memory_bytes() -> int:
	var total := heightfield.memory_bytes() + _seg.size() * 4 + _edges.size() * 4
	total += (_inside.size() + _seg_start.size() + _seg_list.size()) * 4
	total += (_zone_start.size() + _zone_list.size()) * 4 + _dry_cells.size()
	total += (_edge_start.size() + _edge_list.size() + _area_levels.size()) * 4
	total += _edge_a.size() * 24
	return total


# --- shaping ----------------------------------------------------------------------------------


## Vector3(height, shore share, dry) at `p`: the water beds, else the bank of the nearest water
## edge, else the DEM (pulled towards the rim of a lake far off it, `_pull`); dry is 1 where `_dry`
## is true, else 0 (the same shore distances and segments decide it).
func _shape(p: Vector2) -> Vector3:
	var base := heightfield.height_m(p)
	var water := INF
	var land := base
	var land_run := INF
	var shore := 0.0
	var land_seg := -1
	var shore_cell := _cell_index(p, _shore_cell, _shore_dims)
	var cell := _cell_index(p, settings.index_cell_m, _seg_dims)
	var dry := shore_cell >= 0 and cell >= 0 and _inside[shore_cell] == 0
	var nearest := PackedFloat64Array()
	if (
		shore_cell >= 0
		and (_inside[shore_cell] != 0 or _edge_start[shore_cell] != _edge_start[shore_cell + 1])
	):
		nearest = _shore_distances_at(shore_cell, p)
		for i in range(1, nearest.size(), 2):
			if nearest[i] <= DRY_MARGIN_M:
				dry = false
	if cell >= 0:
		# On land only the segment with the shortest run (the first of equal ones) shapes the
		# ground: the others are measured, and only that one's bank is computed.
		var best_o := -1
		var best_t := 0.0
		var best_q := Vector2.ZERO
		var best_d := 0.0
		var best_hw := 0.0
		for k in range(_zone_start[cell], _zone_start[cell + 1]):
			var s := _zone_list[k]
			var o := s * STRIDE
			var a := Vector2(_seg[o], _seg[o + 1])
			var b := Vector2(_seg[o + 2], _seg[o + 3])
			# WaterGeom.project inline (TASK-278: the hottest loop of the ground), bit for bit.
			var ab := b - a
			var len2 := ab.length_squared()
			var t := 0.0 if len2 < 1e-12 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var q := a.lerp(b, t)
			var d := q.distance_to(p)
			if d >= _seg[o + STRIDE - 1]:
				continue
			var hw := lerpf(_seg[o + 5], _seg[o + 5 + _END], t)
			if d <= hw + DRY_MARGIN_M:
				dry = false
			if d <= hw:
				water = minf(water, _river(o, p, base, t, q, d, hw).y)
				continue
			# The run as `_river`'s Vector4 holds it.
			var run := Vector2(d - hw, 0.0).x
			if run < land_run:
				land_run = run
				land_seg = s
				best_o = o
				best_t = t
				best_q = q
				best_d = d
				best_hw = hw
		if best_o >= 0:
			var r := _river(best_o, p, base, best_t, best_q, best_d, best_hw)
			land = r.y
			shore = r.w
	if not nearest.is_empty():
		var lake := _lake(p, base, nearest)
		if lake.x > 0.5:
			water = minf(water, lake.y)
		elif lake.z < INF:
			land = _lake_and_river(lake, land, land_run, land_seg, p)
			shore = lake.w if land_run == INF else maxf(shore, lake.w)
	var flag := 1.0 if dry else 0.0
	if water < INF:
		return Vector3(water, 1.0, flag)
	return Vector3(land, shore, flag)


## The land where a lake's bank (`lake` from `_lake`, on land within its band) and the nearest
## river's bank (`river_land`, `river_run` metres past the water of segment `seg`; INF: none) both
## shape the ground. Continuous everywhere (TASK-247):
## - the lake's bank lower: a mouth's bay cut into the river's bank (TASK-229: no bank standing
##   over the lake's water), back on the river's bank by the end of the lake's fade, and near the
##   river never below its water;
## - the lake's bank higher: the two banks averaged by inverse squared distance, the lake's share
##   fading out towards the edge of its band.
func _lake_and_river(
	lake: Vector4, river_land: float, river_run: float, seg: int, p: Vector2
) -> float:
	if river_run == INF or seg < 0:
		return lake.y
	var top := settings.lake_bank_m / settings.lake_bank_slope
	var fade_end := top + settings.fade_m
	if lake.y < river_land:
		var floor_h := minf(river_land, _surface_of(seg, p))
		var cut := lerpf(
			maxf(lake.y, floor_h), lake.y, _smooth(RIVER_FLOOR_M.x, RIVER_FLOOR_M.y, river_run)
		)
		return lerpf(cut, river_land, _smooth(top, fade_end, lake.z))
	var wl := (1.0 - _smooth(fade_end, _band, lake.z)) / maxf(lake.z * lake.z, 1e-4)
	var wr := 1.0 / maxf(river_run * river_run, 1e-4)
	return (wl * lake.y + wr * river_land) / (wl + wr)


## The segment at `_seg` offset `o` at `p`, within its zone: `d` metres from its line at `t`
## (`q` the nearest point), `hw` its half width there. Vector4(in water 1 / 0, height, run past
## the water edge, shore share).
func _river(o: int, p: Vector2, base: float, t: float, q: Vector2, d: float, hw: float) -> Vector4:
	var e := o + 4
	var surface := lerpf(_seg[e], _seg[e + _END], t)
	if d <= hw:
		var bed := surface - lerpf(_seg[e + 2], _seg[e + 2 + _END], t)
		var rise := _smooth(hw * settings.bed_flat_share, hw, d)
		return Vector4(1.0, lerpf(bed, surface, rise), d - hw, 1.0)
	var along := Vector2(_seg[o + 2], _seg[o + 3]) - Vector2(_seg[o], _seg[o + 1])
	var normal := Vector2(along.y, -along.x)  # left of the flow (WaterGeom.vertex_normal)
	var left := normal.dot(p - q) > 0.0
	var k := 3 if left else 5
	var height := lerpf(_seg[e + k], _seg[e + k + _END], t)
	var steep := maxf(lerpf(_seg[e + k + 1], _seg[e + k + 1 + _END], t), 1e-3)
	var inner := lerpf(_seg[e + (7 if left else 8)], _seg[e + (7 if left else 8) + _END], t)
	var plain_w := lerpf(_seg[e + 9], _seg[e + 9 + _END], t)
	var run := d - hw
	var top_h := maxf(height, settings.min_bank_m)
	var top := top_h / steep
	if run <= top:
		return Vector4(0.0, surface + run * steep, run, 1.0 - _smooth(0.0, top, run))
	var fade := settings.fade_m
	var straight := lerpf(surface + top_h, base, _smooth(top, top + fade, run))
	if inner <= 0.0:
		return Vector4(0.0, straight, run, 0.0)
	var cap := surface + maxf(settings.floodplain_max_m, top_h)
	var plain := minf(maxf(base, surface + top_h), cap)
	var flat := lerpf(surface + top_h, plain, _smooth(top, top + plain_w * 0.5, run))
	var flood := lerpf(flat, base, _smooth(top + plain_w, top + plain_w + fade, run))
	return Vector4(0.0, lerpf(straight, flood, inner), run, 0.0)


## The water surface of segment `s` beside `p`.
func _surface_of(s: int, p: Vector2) -> float:
	var o := s * STRIDE
	var t := WaterGeom.project(p, Vector2(_seg[o], _seg[o + 1]), Vector2(_seg[o + 2], _seg[o + 3]))
	return lerpf(_seg[o + 4], _seg[o + 4 + _END], t)


## Signed distance from `p` to the shoreline of each lake, pond and river area whose band reaches
## it: pairs (body index, metres – negative inside the water), in the order the bodies are first
## met; empty when none does.
func _shore_distances(p: Vector2) -> PackedFloat64Array:
	return _shore_distances_at(_cell_index(p, _shore_cell, _shore_dims), p)


## `_shore_distances` of `p` in shore cell `cell` (-1: none).
func _shore_distances_at(cell: int, p: Vector2) -> PackedFloat64Array:
	var nearest := PackedFloat64Array()
	if cell < 0:
		return nearest
	# The sign of a body's nearest edge says whether `p` lies in that body; an edge of another body
	# nearby says nothing about it. So each body's nearest edge is found. A body's edges are one run
	# of the cell's list (`_index_shores` numbers them body by body): only its nearest edge's sign is
	# computed (`_edge_distance`), the others are just measured (TASK-303: the hot loop of every
	# ground query near a lake; the point of `_edge_distance`, bit for bit).
	var list := _edge_list
	var starts := _edge_a
	var vectors := _edge_ab
	var lengths := _edge_len2
	var body_end := 0
	var best := INF
	var best_edge := -1
	for k in range(_edge_start[cell], _edge_start[cell + 1]):
		var e := list[k]
		if e >= body_end:
			if best_edge >= 0:
				nearest.append(_edges[best_edge * _EDGE + 4])
				nearest.append(_edge_distance(best_edge, p))
			body_end = _edge_end[e]
			best = INF
		var a := starts[e]
		var ab := vectors[e]
		var d := p.distance_to(a + ab * clampf((p - a).dot(ab) / lengths[e], 0.0, 1.0))
		if d < best:
			best = d
			best_edge = e
	if best_edge >= 0:
		nearest.append(_edges[best_edge * _EDGE + 4])
		nearest.append(_edge_distance(best_edge, p))
	# The body this cell lies in has no edge within the band of the cell when `p` is deep inside it
	# (the edges here are another body's, or none): it counts all the same.
	var inner := _inside[cell] - 1
	if inner >= 0 and _pair_of(nearest, inner) < 0:
		nearest.append(inner)
		nearest.append(-_band)
	return nearest


## Index of body `body`'s pair in `nearest` (`_shore_distances`), -1 when it has none.
static func _pair_of(nearest: PackedFloat64Array, body: float) -> int:
	for i in range(0, nearest.size(), 2):
		if nearest[i] == body:
			return i
	return -1


## Pulls the render heightfield towards the rim of each lake far off it (`_pull`), at its lattice
## points around those lakes, through a temporary wide shore index. Baked into the field once, so
## the rivers' banks and the queries see the same ground and a query costs nothing more.
## True when it changed the field.
func _pull_heightfield(split: WorkSplit) -> bool:
	var box := Rect2()
	var any := false
	for bi in network.bodies.size():
		if _fades[bi] > settings.fade_m:
			var grown := network.bodies[bi].box.grow(_bands[bi])
			box = grown if not any else box.merge(grown)
			any = true
	if not any:
		return false
	_index_shores(split, true)
	# The pull is smooth (it fades over 80 m and more): measured every PULL_STRIDE lattice cells,
	# bilinear in between.
	box = box.intersection(area)
	var step := heightfield.cell_m * PULL_STRIDE
	var origin := (box.position / step).floor() * step
	var dims := Vector2i(((box.end - origin) / step).ceil()) + Vector2i.ONE
	var offsets := PackedFloat32Array()
	for part: PackedFloat32Array in split.bands(
		_pull_rows.bind(origin, step, dims.x), dims.y, _PULL_BAND
	):
		offsets.append_array(part)
	heightfield.add_offsets(origin, step, dims, offsets, split)
	return true


## The pull's offsets (metres) at the rows `from` .. `to` - 1 of its lattice (`width` points a
## row, `step` metres apart from `origin`); reads only.
func _pull_rows(from: int, to: int, origin: Vector2, step: float, width: int) -> PackedFloat32Array:
	var offsets := PackedFloat32Array()
	offsets.resize((to - from) * width)
	for j in range(from, to):
		for i in width:
			var q := origin + Vector2(i, j) * step
			var cell := _cell_index(q, _shore_cell, _shore_dims)
			if cell < 0 or (_edge_start[cell] == _edge_start[cell + 1] and _inside[cell] == 0):
				continue  # no pulling lake near
			var nearest := _shore_distances_at(cell, q)
			if not nearest.is_empty():
				var h := heightfield.height_m(q)
				offsets[(j - from) * width + i] = _pull(nearest, h, q) - h
	return offsets


## The DEM `dem` at `p` pulled towards the rim (`lake_bank_m` above the level) of each lake whose
## fade is longer than `fade_m` (a level far off the smoothed DEM, `_fit_fades`, TASK-247): fully
## within the bank top, less out to the end of the body's fade. Overlapping pulls are averaged by
## inverse squared shore distance, so the result is continuous and each shore is met exactly.
func _pull(nearest: PackedFloat64Array, dem: float, p: Vector2) -> float:
	if nearest.is_empty():
		return dem
	var top := settings.lake_bank_m / settings.lake_bank_slope
	var sum := 0.0
	var weights := 0.0
	for i in range(0, nearest.size(), 2):
		var b := int(nearest[i])
		var fade := _fades[b]
		if fade <= settings.fade_m:
			continue
		var r := maxf(nearest[i + 1], 0.0)
		var a := 1.0 - _smooth(top, top + fade, r)
		if a <= 0.0:
			continue
		var w := a / maxf(r * r, 1.0)
		var level := network.bodies[b].level
		if network.bodies[b].kind == WaterGeometry.PolygonKind.RIVER:
			var surface := _nearest_surface(p)
			level = level if is_nan(surface) else surface
		sum += w * a * (level + settings.lake_bank_m - dem)
		weights += w
	return dem + sum / weights if weights > 0.0 else dem


## Lakes, ponds and river areas at `p` (`nearest` from `_shore_distances`): Vector4(in water 1 / 0,
## height, distance from the nearest shoreline (INF beyond the shore band), shore share). In the
## water of any body the ground is the lowest of their beds (two lakes that touch or overlap: a
## mouth's bay, a lake and a river area of the data). On land each shore within the band gives its
## bank, back on `base` by the end of `fade_m`; several are averaged by inverse squared distance,
## fading out towards the band's edge, so the ground has no step where the nearest shore changes
## (TASK-247) and meets each shoreline exactly.
func _lake(p: Vector2, base: float, nearest: PackedFloat64Array) -> Vector4:
	var wet := Vector4(0.0, INF, INF, 0.0)
	var top := settings.lake_bank_m / settings.lake_bank_slope
	var fade_end := top + settings.fade_m
	var shore := INF
	var share := 0.0
	var sum := 0.0
	var weights := 0.0
	for i in range(0, nearest.size(), 2):
		var b := int(nearest[i])
		var r := nearest[i + 1]
		if r < 0.0:
			var bed := _lake_bed(b, p, r)
			if bed.y < wet.y:
				wet = bed
			continue
		if r >= _band:
			continue
		shore = minf(shore, r)
		share = maxf(share, 1.0 - _smooth(0.0, top, r))
		var bank := _body_level(b, p) + minf(r, top) * settings.lake_bank_slope
		# Back into `base` by the end of the fade (TASK-247: a bank held at the lake level out to
		# the band over a DEM lower than the lake stood there as a plateau with a vertical cut).
		var h := lerpf(bank, base, _smooth(top, fade_end, r))
		var w := (1.0 - _smooth(fade_end, _band, r)) / maxf(r * r, 1e-4)
		sum += w * h
		weights += w
	if wet.x > 0.5:
		return wet
	if weights <= 0.0:
		return Vector4(0.0, base, INF, 0.0)
	return Vector4(0.0, sum / weights, shore, share)


## The bed of body `body` at `p`, `signed` metres from its shore (negative: inside).
func _lake_bed(body: int, p: Vector2, signed: float) -> Vector4:
	var depth := minf(settings.lake_max_depth_m, -signed * settings.lake_shore_slope)
	return Vector4(1.0, _body_level(body, p) - depth, signed, 1.0)


func _body_level(body: int, p: Vector2) -> float:
	var b := network.bodies[body]
	if b.kind != WaterGeometry.PolygonKind.RIVER:
		return b.level
	var f := (p - area.position) / _shore_cell
	var i := clampi(floori(f.x), 0, _shore_dims.x - 1)
	var j := clampi(floori(f.y), 0, _shore_dims.y - 1)
	var side := _shore_dims.x + 1
	var o := j * side + i
	var h00 := _area_levels[o]
	var h10 := _area_levels[o + 1]
	var h01 := _area_levels[o + side]
	var h11 := _area_levels[o + side + 1]
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		var near := network.nearest_reach(p, _AREA_REACH_M)
		return float(near["surface"]) if not near.is_empty() else b.level
	var u := f.x - i
	var v := f.y - j
	return lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)


## Fills `_area_levels` at the corners of every shore cell in or near a river area.
func _fill_area_levels() -> void:
	var side := _shore_dims.x + 1
	_area_levels = PackedFloat32Array()
	_area_levels.resize(side * (_shore_dims.y + 1))
	_area_levels.fill(NAN)
	for body in network.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			continue
		# Only the cells its edges' bands or its inside can reach (TASK-303), one cell to spare.
		var box := body.box.grow(_band + _shore_cell)
		var c0 := Vector2i(((box.position - area.position) / _shore_cell).floor()).maxi(0)
		var c1 := Vector2i(((box.end - area.position) / _shore_cell).floor()).min(
			_shore_dims - Vector2i.ONE
		)
		for j in range(c0.y, c1.y + 1):
			for i in range(c0.x, c1.x + 1):
				if _near_area(j * _shore_dims.x + i):
					_fill_area_corners(i, j)


## Whether shore cell `cell` lies in a river area or within the band of one's shore.
func _near_area(cell: int) -> bool:
	if _inside[cell] > 0 and _is_area(_inside[cell] - 1):
		return true
	for k in range(_edge_start[cell], _edge_start[cell + 1]):
		if _is_area(int(_edges[_edge_list[k] * _EDGE + 4])):
			return true
	return false


func _fill_area_corners(i: int, j: int) -> void:
	for corner: Vector2i in [
		Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)
	]:
		var o := corner.y * (_shore_dims.x + 1) + corner.x
		if is_nan(_area_levels[o]):
			_area_levels[o] = _nearest_surface(area.position + Vector2(corner) * _shore_cell)


## The surface of the reach nearest to `p`: from the segment index (the segments whose shaping
## reaches `p`), else WaterNetwork.nearest_reach within _AREA_REACH_M; NAN without one.
func _nearest_surface(p: Vector2) -> float:
	var cell := _cell_index(p, settings.index_cell_m, _seg_dims)
	var best := INF
	var surface := NAN
	if cell >= 0:
		for k in range(_seg_start[cell], _seg_start[cell + 1]):
			var o := _seg_list[k] * STRIDE
			var a := Vector2(_seg[o], _seg[o + 1])
			var b := Vector2(_seg[o + 2], _seg[o + 3])
			var t := WaterGeom.project(p, a, b)
			var d := a.lerp(b, t).distance_squared_to(p)
			if d < best:
				best = d
				surface = lerpf(_seg[o + 4], _seg[o + 4 + _END], t)
	if not is_nan(surface):
		return surface
	var near := network.nearest_reach(p, _AREA_REACH_M)
	return float(near["surface"]) if not near.is_empty() else NAN


func _is_area(body: int) -> bool:
	return network.bodies[body].kind == WaterGeometry.PolygonKind.RIVER


## Whether the network holds any river area.
func _has_areas() -> bool:
	for bi in network.bodies.size():
		if _is_area(bi):
			return true
	return false


## Signed distance from shore edge `e` to `p`: negative on the water side.
func _edge_distance(e: int, p: Vector2) -> float:
	var o := e * _EDGE
	var a := Vector2(_edges[o], _edges[o + 1])
	var b := Vector2(_edges[o + 2], _edges[o + 3])
	var t := WaterGeom.project(p, a, b)
	var q := a.lerp(b, t)
	var d := q.distance_to(p)
	var ab := b - a
	var own := Vector2(-ab.y, ab.x).normalized()
	var side: float
	if t <= 0.0:
		side = (p - a).dot(own + Vector2(_edges[o + 5], _edges[o + 6]))
	elif t >= 1.0:
		side = (p - b).dot(own + Vector2(_edges[o + 7], _edges[o + 8]))
	else:
		side = (p - q).dot(own)
	return -d if side > 0.0 else d


static func _smooth(a: float, b: float, x: float) -> float:
	if b <= a:
		return 1.0 if x >= b else 0.0
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# --- indices ----------------------------------------------------------------------------------


func _cell_index(p: Vector2, size: float, dims: Vector2i) -> int:
	var cx := floori((p.x - area.position.x) / size)
	var cz := floori((p.y - area.position.y) / size)
	if cx < 0 or cz < 0 or cx >= dims.x or cz >= dims.y:
		return -1
	return cz * dims.x + cx


func _index_reaches() -> void:
	var s := settings
	_seg = PackedFloat32Array()
	_carve_margin = INF
	_seg_dims = WaterCells.grid_dims(area, s.index_cell_m)
	var pairs := PackedInt32Array()
	var tight := PackedInt32Array()
	for reach in network.reaches:
		for i in reach.points.size() - 1:
			var number := _seg.size() / STRIDE
			var a := reach.points[i]
			var b := reach.points[i + 1]
			_seg.append_array(PackedFloat32Array([a.x, a.y, b.x, b.y]))
			var zone := maxf(_append_end(reach, i), _append_end(reach, i + 1))
			_seg.append(zone)
			# The zone as stored (float32) beyond the widest stored half width.
			var o := number * STRIDE
			var hw := maxf(_seg[o + 5], _seg[o + 5 + _END])
			_carve_margin = minf(_carve_margin, _seg[o + STRIDE - 1] - hw)
			var box := Rect2(a, Vector2.ZERO).expand(b).grow(zone)
			WaterCells.register(pairs, area.position, _seg_dims, s.index_cell_m, box, number)
			WaterCells.register_capsule(
				tight, a, b, zone + _INDEX_SLACK_M, area.position, s.index_cell_m, _seg_dims, number
			)
	var index := WaterCells.compress(pairs, _seg_dims.x * _seg_dims.y)
	_seg_start = index[0]
	_seg_list = index[1]
	index = WaterCells.compress(tight, _seg_dims.x * _seg_dims.y)
	_zone_start = index[0]
	_zone_list = index[1]


## Appends the cross-section numbers of vertex `v`; returns its reach from the line.
func _append_end(reach: WaterNetwork.Reach, v: int) -> float:
	var s := settings
	var hw := reach.width[v] * 0.5
	var inner_left := 1.0 if reach.cut_bank_right[v] == 1 else 0.0
	var inner_right := 1.0 if reach.cut_bank_left[v] == 1 else 0.0
	var plain := s.floodplain_width(reach.width[v])
	(
		_seg
		. append_array(
			PackedFloat32Array(
				[
					reach.surface[v],
					hw,
					reach.bed_depth[v],
					reach.bank_height_left[v],
					reach.bank_steepness_left[v],
					reach.bank_height_right[v],
					reach.bank_steepness_right[v],
					inner_left,
					inner_right,
					plain,
				]
			)
		)
	)
	var top_left := (
		maxf(reach.bank_height_left[v], s.min_bank_m) / maxf(reach.bank_steepness_left[v], 1e-3)
	)
	var top_right := (
		maxf(reach.bank_height_right[v], s.min_bank_m) / maxf(reach.bank_steepness_right[v], 1e-3)
	)
	# The floodplain only widens the inner side of a bend (most vertices have none).
	var left := top_left + (plain if inner_left > 0.0 else 0.0)
	var right := top_right + (plain if inner_right > 0.0 else 0.0)
	return hw + maxf(left, right) + s.fade_m + 1.0


## Indexes the shore edges of every body within the shore band (`wide`: only the bodies that pull
## the ground, `_pull_heightfield`, within their own band).
func _index_shores(split: WorkSplit, wide := false) -> void:
	var s := settings
	_edges = PackedFloat32Array()
	_edge_a = PackedVector2Array()
	_edge_ab = PackedVector2Array()
	_edge_len2 = PackedFloat32Array()
	_edge_end = PackedInt32Array()
	_shore_cell = s.cell_m * (PULL_STRIDE if wide else 1)
	_shore_dims = WaterCells.grid_dims(area, _shore_cell)
	_inside = PackedInt32Array()
	_inside.resize(_shore_dims.x * _shore_dims.y)
	# Lakes and ponds first, so they win over a river area where both lie (as WaterNetwork.water_at).
	var order: Array[int] = []
	for still: bool in [true, false]:
		for bi in network.bodies.size():
			if (network.bodies[bi].kind == WaterGeometry.PolygonKind.STILL) == still:
				order.append(bi)
	for bi in order:
		var body := network.bodies[bi]
		if wide and _fades[bi] <= s.fade_m:
			continue
		var band := _bands[bi] if wide else _band
		if not body.box.grow(band).intersects(area):
			continue
		for ri in body.rings.size():
			var ring := WaterGeom.oriented(body.rings[ri], ri == 0)
			if wide:
				# The pull fades over a hundred metres and more: a shore a fifth of the band coarse
				# is fine enough, and far fewer edges are indexed and measured.
				ring = WaterGeom.coarse_ring(ring, band * 0.2)
			var n := ring.size()
			for i in n:
				var a := ring[i]
				var b := ring[(i + 1) % n]
				if a.distance_squared_to(b) < 1e-8:
					continue
				_edge_a.append(a)
				_edge_ab.append(b - a)
				_edge_len2.append(a.distance_squared_to(b))
				var before := WaterGeom.water_normal(ring[(i - 1 + n) % n], a)
				var after := WaterGeom.water_normal(b, ring[(i + 2) % n])
				_edges.append_array(
					PackedFloat32Array(
						[a.x, a.y, b.x, b.y, bi, before.x, before.y, after.x, after.y]
					)
				)
		var first := _edge_end.size()
		_edge_end.resize(_edge_a.size())
		for e in range(first, _edge_end.size()):
			_edge_end[e] = _edge_end.size()
		_fill_inside(bi)
	var box_of := func(e: int) -> Rect2:
		var o := e * _EDGE
		var band := _bands[int(_edges[o + 4])] if wide else _band
		var b := Vector2(_edges[o + 2], _edges[o + 3])
		return Rect2(Vector2(_edges[o], _edges[o + 1]), Vector2.ZERO).expand(b).grow(band)
	var index := WaterCells.index_boxes(
		box_of, _edges.size() / _EDGE, area.position, _shore_dims, _shore_cell, split
	)
	_edge_start = index[0]
	_edge_list = index[1]
	if not wide:
		_fill_area_levels()


## Each body's fade (`_fades`) and band (`_bands`, how far its edges are indexed). A lake whose
## level lies far off the DEM around it (a level from finer data than the smoothed DEM: a pond on a
## hill top the smoothing took away, or in a kettle hole it filled) pulls the DEM towards its rim
## (`_pull`) over a fade long enough that the ground is at most `lake_fade_max_slope` steep (a
## smoothstep is 1.5 x its mean slope at its middle), up to `lake_fade_max_m`; the others keep
## `fade_m` and no pull.
func _fit_fades() -> void:
	var s := settings
	_shore_cell = s.cell_m
	_band = s.shore_band_m()
	var top := s.lake_bank_m / s.lake_bank_slope
	_fades = PackedFloat32Array()
	_bands = PackedFloat32Array()
	for body in network.bodies:
		var probes := PackedVector2Array()
		var ring := body.rings[0]
		var every := maxi(1, ring.size() / 256)
		for i in range(0, ring.size(), every):
			probes.append(ring[i])
		var around := body.box.grow(top + s.fade_m)
		for k in 9:
			if k != 4:
				probes.append(around.position + around.size * Vector2(k % 3, k / 3) * 0.5)
		var river := body.kind == WaterGeometry.PolygonKind.RIVER
		var offset := 0.0
		for p in probes:
			var level := _nearest_surface(p) if river else body.level
			if is_nan(level):
				level = body.level
			offset = maxf(offset, absf(level + s.lake_bank_m - heightfield.height_m(p)))
		# + fade_m: the bank's own blend (over fade_m) adds to the pull's slope where they overlap.
		var fade := 1.5 * offset / s.lake_fade_max_slope
		fade = s.fade_m if fade <= s.fade_m else minf(fade + s.fade_m, s.lake_fade_max_m)
		_fades.append(fade)
		_bands.append(maxf(_band, top + fade))


## Marks the shore cells whose centre lies in body `bi` (even-odd scanlines over all its rings)
## with bi + 1, where no earlier body marked them.
func _fill_inside(bi: int) -> void:
	var body := network.bodies[bi]
	var cell := _shore_cell
	var row0 := maxi(ceili((body.box.position.y - area.position.y) / cell - 0.5), 0)
	var row1 := mini(floori((body.box.end.y - area.position.y) / cell - 0.5), _shore_dims.y - 1)
	if row1 < row0:
		return
	var rows := []
	for r in row1 - row0 + 1:
		rows.append([])
	for ring in body.rings:
		var n := ring.size()
		for i in n:
			var a := ring[i]
			var b := ring[(i + 1) % n]
			if a.y == b.y:
				continue
			var lo := minf(a.y, b.y)
			var hi := maxf(a.y, b.y)
			# Rows whose centre z lies in [lo, hi).
			var r0 := maxi(ceili((lo - area.position.y) / cell - 0.5), row0)
			var r1 := mini(ceili((hi - area.position.y) / cell - 0.5) - 1, row1)
			for r in range(r0, r1 + 1):
				var z := area.position.y + (r + 0.5) * cell
				(rows[r - row0] as Array).append(a.x + (z - a.y) / (b.y - a.y) * (b.x - a.x))
	for k in rows.size():
		var xs: Array = rows[k]
		if xs.size() < 2:
			continue
		xs.sort()
		var line := (row0 + k) * _shore_dims.x
		for m in range(0, xs.size() - 1, 2):
			var x0: float = xs[m]
			var x1: float = xs[m + 1]
			var c0 := maxi(ceili((x0 - area.position.x) / cell - 0.5), 0)
			var c1 := mini(ceili((x1 - area.position.x) / cell - 0.5) - 1, _shore_dims.x - 1)
			for c in range(c0, c1 + 1):
				if _inside[line + c] == 0:
					_inside[line + c] = bi + 1
