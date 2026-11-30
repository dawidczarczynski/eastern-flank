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
## Shore edges (`_edges`): ax, az, bx, bz, body, then the unit water-side normals of the edge
## before and the edge after (at the shared vertices).
var _edges := PackedFloat32Array()
var _edge_start := PackedInt32Array()
var _edge_list := PackedInt32Array()
## Per shore cell without edges: body index + 1 when its centre lies in that water body, else 0.
var _inside := PackedInt32Array()
var _shore_dims := Vector2i.ZERO
var _shore_cell := 25.0
var _band := 50.0
## River areas: the surface of the nearest reach at the shore cell corners ((dims + 1)^2, NAN where
## no river area is near), bilinear in between.
var _area_levels := PackedFloat32Array()


## The conditioned terrain of `grid` (tiles with `elevation_m`, `HexGrid.water()`); null when the
## grid has no real heights or no water. One world unit = `metres_per_unit`.
static func for_grid(
	grid: HexGrid,
	metres_per_unit: float,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null
) -> WaterTerrain:
	var water := grid.water() if grid != null else null
	if water == null or water.problem() != "" or not _has_metres(grid):
		return null
	return build(grid, water, metres_per_unit, settings, net_settings)


static func build(
	grid: HexGrid,
	water: WaterGeometry,
	metres_per_unit: float,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null
) -> WaterTerrain:
	var s := settings if settings != null else WaterTerrainSettings.shipped()
	var field := RenderHeightfield.new(grid, metres_per_unit, s)
	return from_field(
		field, water, metres_per_unit, vertical_of(grid, metres_per_unit), s, net_settings
	)


## The conditioned terrain over `field` (its `bounds`, grown by AREA_MARGIN_M, are primed and
## indexed): the network of `water` is built on the field's heights. `vertical` maps metres to
## the drawn height (`to_world_y`).
static func from_field(
	field: RenderHeightfield,
	water: WaterGeometry,
	metres_per_unit: float,
	vertical_scale: Vector2,
	settings: WaterTerrainSettings = null,
	net_settings: WaterNetworkSettings = null
) -> WaterTerrain:
	var t := WaterTerrain.new()
	t.settings = settings if settings != null else WaterTerrainSettings.shipped()
	t.metres_per_unit = metres_per_unit
	t.vertical = vertical_scale
	t.heightfield = field
	t.area = field.bounds().grow(AREA_MARGIN_M)
	field.prime(field.bounds().grow(PRIME_MARGIN_M))
	t.network = WaterNetwork.build(water, field.height_m, net_settings)
	t._index_reaches()
	t._index_shores()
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
	var h := height_m(p)
	var cell := _cell_index(p, settings.index_cell_m, _seg_dims)
	if cell < 0:
		return to_world_y(h)
	var step_m := step_units * metres_per_unit
	var full := settings.carve_full_steps * step_m
	var fade := settings.carve_fade_steps * step_m
	var narrow := settings.bed_min_steps * step_m
	var lowered := h
	var lifted := -INF
	for k in range(_seg_start[cell], _seg_start[cell + 1]):
		var o := _seg_list[k] * STRIDE
		var a := Vector2(_seg[o], _seg[o + 1])
		var b := Vector2(_seg[o + 2], _seg[o + 3])
		var t := WaterGeom.project(p, a, b)
		var d := a.lerp(b, t).distance_to(p)
		var e := o + 4
		var hw := lerpf(_seg[e + 1], _seg[e + 1 + _END], t)
		var run := d - hw
		if run >= fade:
			continue
		var surface := lerpf(_seg[e], _seg[e + _END], t)
		if h <= surface:
			if run < 0.0 and 2.0 * hw < narrow:
				lifted = maxf(lifted, surface)
			continue
		var cut := minf(h - surface, settings.carve_max_m)
		lowered = minf(lowered, h - cut * (1.0 - _smooth(full, fade, run)))
	if lifted > -INF:
		# In a mouth's bay (WaterMouths) the water is the lake's: never lifted above its level.
		var still := network.body_at(p, true)
		if still >= 0:
			lifted = minf(lifted, network.bodies[still].level)
	return to_world_y(maxf(lowered, lifted))


## Drawn height of the water surface at world (x, z), NAN off the water.
func water_level_at(x: float, z: float) -> float:
	var s := network.surface_at(Vector2(x, z) * metres_per_unit)
	return s if is_nan(s) else to_world_y(s)


## Share 0..1 of wet shore at world (x, z): 1 under the water, fading up the bank to 0 at its top.
func shore_at(x: float, z: float) -> float:
	return _shape(Vector2(x, z) * metres_per_unit).y


## The DEM at `p` (metres) before the water shapes it.
func base_m(p: Vector2) -> float:
	return heightfield.height_m(p)


## The conditioned ground height in metres at `p` (metres).
func height_m(p: Vector2) -> float:
	return _shape(p).x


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
	total += (_edge_start.size() + _edge_list.size() + _area_levels.size()) * 4
	return total


# --- shaping ----------------------------------------------------------------------------------


## Vector2(height, shore share) at `p`: the water beds, else the bank of the nearest water edge,
## else the DEM.
func _shape(p: Vector2) -> Vector2:
	var base := heightfield.height_m(p)
	var water := INF
	var land := base
	var land_run := INF
	var shore := 0.0
	var cell := _cell_index(p, settings.index_cell_m, _seg_dims)
	if cell >= 0:
		for k in range(_seg_start[cell], _seg_start[cell + 1]):
			var r := _river(_seg_list[k], p, base)
			if r.x > 0.5:
				water = minf(water, r.y)
			elif r.z < land_run:
				land_run = r.z
				land = r.y
				shore = r.w
	var lake := _lake(p, base)
	if lake.x > 0.5:
		water = minf(water, lake.y)
	elif lake.z < land_run or (lake.z < INF and lake.y < land):
		# By a lake the land is its low shore, also beside a river's higher bank (a mouth's bay
		# cut into the bank, TASK-229: no bank standing over the lake's water).
		land = lake.y
		shore = maxf(shore, lake.w) if lake.z >= land_run else lake.w
	if water < INF:
		return Vector2(water, 1.0)
	return Vector2(land, shore)


## Segment `s` at `p`: Vector4(in water 1 / 0, height, run past the water edge (INF beyond the
## segment's reach), shore share).
func _river(s: int, p: Vector2, base: float) -> Vector4:
	var o := s * STRIDE
	var a := Vector2(_seg[o], _seg[o + 1])
	var b := Vector2(_seg[o + 2], _seg[o + 3])
	var t := WaterGeom.project(p, a, b)
	var q := a.lerp(b, t)
	var d := q.distance_to(p)
	if d >= _seg[o + STRIDE - 1]:
		return Vector4(0.0, base, INF, 0.0)
	var e := o + 4
	var surface := lerpf(_seg[e], _seg[e + _END], t)
	var hw := lerpf(_seg[e + 1], _seg[e + 1 + _END], t)
	if d <= hw:
		var bed := surface - lerpf(_seg[e + 2], _seg[e + 2 + _END], t)
		var rise := _smooth(hw * settings.bed_flat_share, hw, d)
		return Vector4(1.0, lerpf(bed, surface, rise), d - hw, 1.0)
	var along := b - a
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


## Lakes, ponds and river areas at `p`: Vector4(in water 1 / 0, height, distance from the
## shoreline (INF beyond the shore band), shore share).
func _lake(p: Vector2, base: float) -> Vector4:
	var cell := _cell_index(p, _shore_cell, _shore_dims)
	if cell < 0:
		return Vector4(0.0, base, INF, 0.0)
	var first := _edge_start[cell]
	var last := _edge_start[cell + 1]
	if first == last:
		var inside := _inside[cell] - 1
		if inside < 0:
			return Vector4(0.0, base, INF, 0.0)
		return _lake_bed(inside, p, -_band)
	# The sign of a body's nearest edge says whether `p` lies in that body; an edge of another body
	# nearby says nothing about it. So each body's nearest edge is found: in the water of any body
	# the ground is the lowest of their beds (two lakes that touch or overlap: a mouth's bay, a lake
	# and a river area of the data), else the nearest shore's bank.
	var nearest := {}
	for k in range(first, last):
		var e := _edge_list[k]
		var r := _edge_distance(e, p)
		var b := int(_edges[e * _EDGE + 4])
		if absf(r) < absf(float(nearest.get(b, INF))):
			nearest[b] = r
	# The body this cell lies in has no edge within the band of the cell when `p` is deep inside it
	# (the edges here are another body's): it counts all the same.
	var inner := _inside[cell] - 1
	if inner >= 0 and not nearest.has(inner):
		nearest[inner] = -_band
	var wet := Vector4(0.0, INF, INF, 0.0)
	var shore_body := -1
	var shore := INF
	for b: int in nearest:
		var r: float = nearest[b]
		if r < 0.0:
			var bed := _lake_bed(b, p, r)
			if bed.y < wet.y:
				wet = bed
		elif r < shore:
			shore = r
			shore_body = b
	if wet.x > 0.5:
		return wet
	if shore >= _band:
		return Vector4(0.0, base, INF, 0.0)
	var level := _body_level(shore_body, p)
	var top := settings.lake_bank_m / settings.lake_bank_slope
	var bank := level + minf(shore, top) * settings.lake_bank_slope
	var h := lerpf(
		bank, maxf(base, level + settings.lake_bank_m), _smooth(top, top + settings.fade_m, shore)
	)
	return Vector4(0.0, h, shore, 1.0 - _smooth(0.0, top, shore))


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
	for cell in _inside.size():
		var river := _inside[cell] > 0 and _is_area(_inside[cell] - 1)
		for k in range(_edge_start[cell], _edge_start[cell + 1]):
			river = river or _is_area(int(_edges[_edge_list[k] * _EDGE + 4]))
		if not river:
			continue
		var i := cell % _shore_dims.x
		var j := floori(float(cell) / _shore_dims.x)
		for corner: Vector2i in [
			Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)
		]:
			var o := corner.y * side + corner.x
			if not is_nan(_area_levels[o]):
				continue
			var at := area.position + Vector2(corner) * _shore_cell
			_area_levels[o] = _nearest_surface(at)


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


static func _dims(box: Rect2, size: float) -> Vector2i:
	return Vector2i(maxi(ceili(box.size.x / size), 1), maxi(ceili(box.size.y / size), 1))


## Appends (cell, `value`) to `pairs` for every cell (of `size` over `area`) touching `box`.
func _register(
	pairs: PackedInt32Array, dims: Vector2i, size: float, box: Rect2, value: int
) -> void:
	var c0 := Vector2i(
		floori((box.position.x - area.position.x) / size),
		floori((box.position.y - area.position.y) / size)
	)
	var c1 := Vector2i(
		floori((box.end.x - area.position.x) / size), floori((box.end.y - area.position.y) / size)
	)
	for cz in range(maxi(c0.y, 0), mini(c1.y, dims.y - 1) + 1):
		for cx in range(maxi(c0.x, 0), mini(c1.x, dims.x - 1) + 1):
			pairs.append(cz * dims.x + cx)
			pairs.append(value)


## (cell, value) `pairs` as a compressed index: [starts (count + 1), values], values of a cell in
## the order they were registered.
static func _compress(pairs: PackedInt32Array, count: int) -> Array[PackedInt32Array]:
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


func _index_reaches() -> void:
	var s := settings
	_seg_dims = _dims(area, s.index_cell_m)
	var pairs := PackedInt32Array()
	for reach in network.reaches:
		for i in reach.points.size() - 1:
			var number := _seg.size() / STRIDE
			var a := reach.points[i]
			var b := reach.points[i + 1]
			_seg.append_array(PackedFloat32Array([a.x, a.y, b.x, b.y]))
			var zone := maxf(_append_end(reach, i), _append_end(reach, i + 1))
			_seg.append(zone)
			var box := Rect2(a, Vector2.ZERO).expand(b).grow(zone)
			_register(pairs, _seg_dims, s.index_cell_m, box, number)
	var index := _compress(pairs, _seg_dims.x * _seg_dims.y)
	_seg_start = index[0]
	_seg_list = index[1]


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


func _index_shores() -> void:
	var s := settings
	_shore_cell = s.cell_m
	_band = s.shore_band_m()
	_shore_dims = _dims(area, _shore_cell)
	var count := _shore_dims.x * _shore_dims.y
	var pairs := PackedInt32Array()
	_inside = PackedInt32Array()
	_inside.resize(count)
	# Lakes and ponds first, so they win over a river area where both lie (as WaterNetwork.water_at).
	var order: Array[int] = []
	for still: bool in [true, false]:
		for bi in network.bodies.size():
			if (network.bodies[bi].kind == WaterGeometry.PolygonKind.STILL) == still:
				order.append(bi)
	for bi in order:
		var body := network.bodies[bi]
		if not body.box.grow(_band).intersects(area):
			continue
		for ri in body.rings.size():
			var ring := _oriented(body.rings[ri], ri == 0)
			var n := ring.size()
			for i in n:
				var a := ring[i]
				var b := ring[(i + 1) % n]
				if a.distance_squared_to(b) < 1e-8:
					continue
				var before := _normal(ring[(i - 1 + n) % n], a)
				var after := _normal(b, ring[(i + 2) % n])
				var number := _edges.size() / _EDGE
				_edges.append_array(
					PackedFloat32Array(
						[a.x, a.y, b.x, b.y, bi, before.x, before.y, after.x, after.y]
					)
				)
				var box := Rect2(a, Vector2.ZERO).expand(b).grow(_band)
				_register(pairs, _shore_dims, _shore_cell, box, number)
		_fill_inside(bi)
	var index := _compress(pairs, count)
	_edge_start = index[0]
	_edge_list = index[1]
	_fill_area_levels()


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


## `ring` wound so that the water lies to the left of each edge (cross(edge, p - a) > 0): an outer
## ring with a positive area, an island (hole) with a negative one.
static func _oriented(ring: PackedVector2Array, outer: bool) -> PackedVector2Array:
	var area2 := 0.0
	var n := ring.size()
	for i in n:
		area2 += ring[i].cross(ring[(i + 1) % n])
	if (area2 > 0.0) == outer:
		return ring
	var out := ring.duplicate()
	out.reverse()
	return out


## Unit normal towards the water of edge `a` -> `b` (ZERO for a degenerate edge).
static func _normal(a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	return Vector2(-ab.y, ab.x).normalized()
