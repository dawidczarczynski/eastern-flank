class_name WaterNetwork
extends RefCounted
## The one model of all water of a map (TASK-223c, ADR 0034 decisions 1, 2, 5): river reaches,
## water bodies, junctions and crossings, with a hydrologically consistent water surface. Rendering
## (223e), terrain conditioning (223d) and crossing rules (223f) read it; WaterValidator checks it
## through `to_sample`. Pure, deterministic (no GameState.rng), and not changed after `build`.
##
## Positions are metres in the frame of the WaterGeometry it is built from (x east, z south);
## heights are metres above sea level. Reaches run downstream (OSM way order). "Left" / "right"
## bank are seen looking downstream.
##
## Surface profile (`WaterProfile`): lakes first (their level from the data, adjusted where a reach
## between two lakes would otherwise rise or fall too steeply), then the reaches, each after the
## water it flows into (so a main river before its tributaries): the DEM sampled along the line and
## averaged over `smoothing_m`, pinned to the lake level at an inflow / outflow and inside a lake
## and to the other reach at a confluence, non-increasing downstream and no steeper than
## `max_gradient` unless two pins force it.

enum JunctionKind { CONFLUENCE = 0, INFLOW = 1, OUTFLOW = 2 }
enum CrossingKind { BRIDGE = 0, FORD = 1 }

## Side of a spatial index cell, metres.
const CELL_M := 100.0
## Side of a body index cell, metres (bodies can be kilometres wide).
const BODY_CELL_M := 500.0


## One river reach: per-vertex arrays all of `points.size()`.
class Reach:
	extends RefCounted
	var id := 0
	## Index of the first vertex in the whole OSM reach (a cut keeps only a run of it).
	var start := 0
	var reach_class := 0
	var name := ""
	var intermittent := false
	var points := PackedVector2Array()
	## Distance along the reach from its first vertex, metres.
	var along := PackedFloat32Array()
	var width := PackedFloat32Array()
	## Per vertex WaterGeometry.WidthSource of `width` (a measured width is kept by WaterWidths).
	var width_source := PackedByteArray()
	var surface := PackedFloat32Array()
	var bed_depth := PackedFloat32Array()
	## Bank top above the surface, metres, and bank steepness (rise over run).
	var bank_height_left := PackedFloat32Array()
	var bank_height_right := PackedFloat32Array()
	var bank_steepness_left := PackedFloat32Array()
	var bank_steepness_right := PackedFloat32Array()
	## True where the bank is a cut bank (outer side of a bend), false elsewhere.
	var cut_bank_left := PackedByteArray()
	var cut_bank_right := PackedByteArray()
	## Current, m/s.
	var current := PackedFloat32Array()

	func length() -> float:
		return along[along.size() - 1] if not along.is_empty() else 0.0


## A lake, pond or river area: outer ring first, then islands (holes); one surface level.
class Body:
	extends RefCounted
	var id := 0
	var kind := 0  # WaterGeometry.PolygonKind
	var rings: Array[PackedVector2Array] = []
	var level := 0.0
	var box := Rect2()


## Where water meets water: `reach` (index) and `other` (a reach index for a confluence, a body
## index for an inflow / outflow) share `level` at `position`. `at_start` = the reach starts there
## (an outflow, or a side arm leaving another reach), else it ends there.
class Junction:
	extends RefCounted
	var kind := 0  # JunctionKind
	var position := Vector2()
	var level := 0.0
	var reach := -1
	var other := -1
	var at_start := false


## A mouth (WaterMouths, TASK-229): where reach `reach` enters (or, `at_start`, leaves) lake
## `body`. `position` is the reach end on the shore, `direction` points into the lake; the bay
## of the lake runs `length_m` up the reach, `tip_half_m` wide at its tip and `mouth_half_m` at the
## shore, its corners rounded with `fillet_m`; marsh lies within `marsh_m` of `marsh_centre`.
class Mouth:
	extends RefCounted
	var reach := -1
	var at_start := false
	var body := -1
	var position := Vector2()
	var direction := Vector2()
	var length_m := 0.0
	var tip_half_m := 0.0
	var mouth_half_m := 0.0
	var fillet_m := 0.0
	var marsh_centre := Vector2()
	var marsh_m := 0.0


## A bridge or a ford from the data.
class Crossing:
	extends RefCounted
	var kind := 0  # CrossingKind
	var position := Vector2()
	var length_m := 0.0
	var way_id := 0
	var bridge_kind := 0  # WaterGeometry.BridgeKind


var reaches: Array[Reach] = []
var bodies: Array[Body] = []
var junctions: Array[Junction] = []
var crossings: Array[Crossing] = []
var mouths: Array[Mouth] = []
## How many lake levels the build changed so that a reach between two lakes neither rises nor
## falls faster than `max_gradient` (WaterProfile).
var adjusted_lakes := 0

## Vector2i cell -> PackedInt32Array of (reach, segment) pairs.
var _segments := {}
## Vector2i cell -> PackedInt32Array of body indices.
var _body_cells := {}
var _max_half_width := 0.0


## Builds the network of `water` with `dem` = Callable(p: Vector2) -> float, the ground height in
## metres at a point (metres, the frame of `water`). `settings` null = the shipped table.
static func build(
	water: WaterGeometry, dem: Callable, settings: WaterNetworkSettings = null
) -> WaterNetwork:
	var net := WaterNetwork.new()
	var s := settings if settings != null else WaterNetworkSettings.shipped()
	if water == null or water.problem() != "":
		return net
	net._read_reaches(water)
	net._read_bodies(water, dem)
	WaterSmoothing.smooth_rings(net, s)
	WaterNormalize.bodies(net)
	net._read_crossings(water)
	net._index_bodies()
	WaterJoins.split_at_lakes(net)
	net._index_reaches()
	if WaterJoins.snap_ends(net, s) > 0:
		net._index_reaches()
	WaterProfile.solve(net, dem, s)
	WaterWidths.shape(net, s)
	net._index_reaches()
	WaterBanks.shape(net, dem, s)
	WaterSmoothing.smooth_reaches(net, s)
	net._index_reaches()
	if WaterMouths.shape(net, s) > 0:
		net._index_bodies()
	return net


# --- queries ----------------------------------------------------------------------------------


## The water surface at `p` in metres; NAN where there is no water. A lake gives its level, a river
## channel (within half its width of the line) the reach's surface there, a river area the surface
## of the reach nearest to it.
func surface_at(p: Vector2) -> float:
	var hit := water_at(p)
	match hit["kind"]:
		&"body":
			var body := bodies[int(hit["index"])]
			if body.kind == WaterGeometry.PolygonKind.RIVER:
				var near := nearest_reach(p, body.box.size.length())
				if not near.is_empty():
					return near["surface"]
			return body.level
		&"reach":
			return float(hit["surface"])
	return NAN


## What water `p` is in: {kind: &"body" | &"reach" | &"none", index: int} (a reach hit also has
## `surface`). A lake or pond wins over a river channel, a channel over a river area.
func water_at(p: Vector2) -> Dictionary:
	var still := body_at(p, true)
	if still >= 0:
		return {"kind": &"body", "index": still}
	var near := nearest_reach(p, _max_half_width)
	if not near.is_empty() and float(near["distance"]) <= float(near["width"]) * 0.5:
		return {"kind": &"reach", "index": near["reach"], "surface": near["surface"]}
	var area := body_at(p, false)
	if area >= 0:
		return {"kind": &"body", "index": area}
	return {"kind": &"none", "index": -1}


## Every water polygon the straight move `a` -> `b` crosses, in order along it: {kind: &"reach" |
## &"body", index, entry: Vector2, exit: Vector2, t_entry, t_exit (0..1 along the move)}. A reach's
## polygon is its channel (the line widened by its width); a move that starts or ends in water has
## its entry / exit at `a` / `b`.
func crossings_of(a: Vector2, b: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var box := Rect2(a, Vector2.ZERO).expand(b).grow(_max_half_width + 1.0)
	for r in reaches_in(box):
		var intervals := PackedFloat32Array()
		var reach := reaches[r]
		for i in reach.points.size() - 1:
			var quad := _channel_quad(reach, i)
			intervals.append_array(WaterGeom.convex_interval(a, b, quad))
		for pair in WaterGeom.union_intervals(intervals):
			out.append(_crossing(&"reach", r, a, b, pair))
	for i in bodies.size():
		var body := bodies[i]
		if not body.box.intersects(box, true):
			continue
		for pair in WaterGeom.union_intervals(WaterGeom.segment_intervals(a, b, body.rings)):
			out.append(_crossing(&"body", i, a, b, pair))
	out.sort_custom(
		func(x: Dictionary, y: Dictionary) -> bool:
			if x["t_entry"] != y["t_entry"]:
				return x["t_entry"] < y["t_entry"]
			return x["index"] < y["index"]
	)
	return out


## The point of any reach nearest to `p` within `radius` metres: {reach, segment, t, distance,
## point, surface, width}; empty when none. Ties go to the lower reach, then segment index (as
## WaterValidator). `exclude` is a reach index left out.
func nearest_reach(p: Vector2, radius: float, exclude: int = -1) -> Dictionary:
	var best := {}
	var best_d := INF
	var best_key := Vector2i(1 << 30, 1 << 30)
	var c0 := _cell(p - Vector2(radius, radius), CELL_M)
	var c1 := _cell(p + Vector2(radius, radius), CELL_M)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var list: PackedInt32Array = _segments.get(Vector2i(cx, cy), PackedInt32Array())
			for k in range(0, list.size(), 2):
				var r := list[k]
				if r == exclude:
					continue
				var key := Vector2i(r, list[k + 1])
				var reach := reaches[r]
				var sa := reach.points[key.y]
				var sb := reach.points[key.y + 1]
				var t := WaterGeom.project(p, sa, sb)
				var q := sa.lerp(sb, t)
				var d := q.distance_to(p)
				if d > radius:
					continue
				if (
					d < best_d
					or (
						d == best_d
						and (key.x < best_key.x or (key.x == best_key.x and key.y < best_key.y))
					)
				):
					best_d = d
					best_key = key
					best = {
						"reach": r,
						"segment": key.y,
						"t": t,
						"distance": d,
						"point": q,
						"surface": _lerp_at(reach.surface, key.y, t),
						"width": lerpf(reach.width[key.y], reach.width[key.y + 1], t),
					}
	return best


## Index of the body containing `p` (`still` = lakes and ponds only, else river areas only), -1
## when none; the lowest index wins.
func body_at(p: Vector2, still: bool) -> int:
	var list: PackedInt32Array = _body_cells.get(_cell(p, BODY_CELL_M), PackedInt32Array())
	for i in list:
		var body := bodies[i]
		if (body.kind == WaterGeometry.PolygonKind.STILL) != still:
			continue
		if body.box.has_point(p) and WaterGeom.inside(p, body.rings):
			return i
	return -1


## The shore point of the lake or pond (`still`, else river area) nearest to `p` within `radius`
## metres: {body, distance, point}; `p` itself at distance 0 when it lies in one; empty when none.
## Ties go to the lower body index.
func nearest_body(p: Vector2, radius: float, still: bool = true) -> Dictionary:
	var inside := body_at(p, still)
	if inside >= 0:
		return {"body": inside, "distance": 0.0, "point": p}
	var seen := {}
	var best := {}
	var best_d := INF
	var c0 := _cell(p - Vector2(radius, radius), BODY_CELL_M)
	var c1 := _cell(p + Vector2(radius, radius), BODY_CELL_M)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			for b in _body_cells.get(Vector2i(cx, cy), PackedInt32Array()) as PackedInt32Array:
				seen[b] = true
	var candidates := PackedInt32Array(seen.keys())
	candidates.sort()
	for b in candidates:
		var body := bodies[b]
		if (body.kind == WaterGeometry.PolygonKind.STILL) != still:
			continue
		if not body.box.grow(radius).has_point(p):
			continue
		for ring in body.rings:
			var n := ring.size()
			for i in n:
				var c := ring[i]
				var d := ring[(i + 1) % n]
				var q := c.lerp(d, WaterGeom.project(p, c, d))
				var dist := q.distance_to(p)
				if dist <= radius and dist < best_d:
					best_d = dist
					best = {"body": b, "distance": dist, "point": q}
	return best


## The network as WaterValidator reads it (positions in world units of `metres_per_unit`);
## `ground` = Callable(x, z) -> metres in world units (WaterTerrain.to_sample), empty = no ground
## rules.
func to_sample(metres_per_unit: float, ground: Callable = Callable()) -> WaterSample:
	var sample := WaterSample.new()
	for reach in reaches:
		var r := WaterSample.Reach.new()
		for p in reach.points:
			r.points.append(p / metres_per_unit)
		r.width_m = reach.width.duplicate()
		r.level = reach.surface.duplicate()
		sample.reaches.append(r)
	sample.ground = ground
	sample.lake_at = func(q: Vector2) -> float:
		var i := body_at(q * metres_per_unit, true)
		return bodies[i].level if i >= 0 else NAN
	sample.lake_near = func(q: Vector2, radius_m: float) -> Dictionary:
		var near := nearest_body(q * metres_per_unit, radius_m)
		if near.is_empty():
			return {}
		return {"distance_m": near["distance"], "level": bodies[int(near["body"])].level}
	sample.in_area = func(q: Vector2) -> bool: return body_at(q * metres_per_unit, false) >= 0
	for crossing in crossings:
		if crossing.kind == CrossingKind.BRIDGE:
			sample.bridges.append(
				{"position": crossing.position / metres_per_unit, "span_m": crossing.length_m}
			)
	return sample


# --- build ------------------------------------------------------------------------------------


func _read_reaches(water: WaterGeometry) -> void:
	var first := 0
	for i in water.reach_count():
		var reach := Reach.new()
		reach.id = water.reach_ids[i]
		reach.start = water.reach_starts[i]
		reach.reach_class = water.reach_classes[i]
		reach.name = water.reach_names[i]
		reach.intermittent = (water.reach_flags[i] & WaterGeometry.FLAG_INTERMITTENT) != 0
		var total := 0.0
		for k in water.reach_sizes[i]:
			var p := water.reach_points[first + k]
			if not reach.points.is_empty():
				var step := p.distance_to(reach.points[reach.points.size() - 1])
				if step < 0.01:
					continue  # a repeated vertex: no zero-length segments
				total += step
			reach.points.append(p)
			reach.along.append(total)
			reach.width.append(maxf(water.reach_widths[first + k], 0.1))
			reach.width_source.append(water.reach_width_sources[first + k])
		first += water.reach_sizes[i]
		if reach.points.size() >= 2:
			reaches.append(reach)


func _read_bodies(water: WaterGeometry, dem: Callable) -> void:
	for i in water.polygon_count():
		var body := Body.new()
		body.id = water.polygon_ids[i]
		body.kind = water.polygon_kinds[i]
		body.rings = water.polygon_rings(i)
		if body.rings.is_empty() or body.rings[0].size() < 3:
			continue
		body.box = Rect2(body.rings[0][0], Vector2.ZERO)
		for p in body.rings[0]:
			body.box = body.box.expand(p)
		body.level = water.polygon_levels[i]
		if water.polygon_level_sources[i] == WaterGeometry.LevelSource.NONE:
			body.level = _shore_level(body.rings[0], dem)
		bodies.append(body)


## 10th percentile of the DEM along a shore ring (as the importer when OSM has no `ele`).
static func _shore_level(ring: PackedVector2Array, dem: Callable) -> float:
	if not dem.is_valid():
		return 0.0
	var heights: Array[float] = []
	for p in ring:
		heights.append(float(dem.call(p)))
	heights.sort()
	return heights[int(floorf((heights.size() - 1) * 0.1))]


func _read_crossings(water: WaterGeometry) -> void:
	for i in water.bridge_count():
		var bridge := Crossing.new()
		bridge.kind = CrossingKind.BRIDGE
		bridge.position = water.bridge_positions[i]
		bridge.length_m = water.bridge_lengths[i]
		bridge.way_id = water.bridge_way_ids[i]
		bridge.bridge_kind = water.bridge_kinds[i]
		crossings.append(bridge)
	for i in water.ford_count():
		var ford := Crossing.new()
		ford.kind = CrossingKind.FORD
		ford.position = water.ford_positions[i]
		ford.length_m = water.ford_lengths[i]
		ford.way_id = water.ford_way_ids[i]
		crossings.append(ford)


func _index_reaches() -> void:
	_segments = {}
	_max_half_width = 0.0
	for r in reaches.size():
		var reach := reaches[r]
		for i in reach.points.size() - 1:
			var box := Rect2(reach.points[i], Vector2.ZERO).expand(reach.points[i + 1])
			_max_half_width = maxf(_max_half_width, maxf(reach.width[i], reach.width[i + 1]) * 0.5)
			var c0 := _cell(box.position, CELL_M)
			var c1 := _cell(box.end, CELL_M)
			for cy in range(c0.y, c1.y + 1):
				for cx in range(c0.x, c1.x + 1):
					var key := Vector2i(cx, cy)
					if not _segments.has(key):
						_segments[key] = PackedInt32Array()
					var list: PackedInt32Array = _segments[key]
					list.append(r)
					list.append(i)
					_segments[key] = list


func _index_bodies() -> void:
	_body_cells = {}
	for b in bodies.size():
		var box := bodies[b].box
		var c0 := _cell(box.position, BODY_CELL_M)
		var c1 := _cell(box.end, BODY_CELL_M)
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var key := Vector2i(cx, cy)
				var list: PackedInt32Array = _body_cells.get(key, PackedInt32Array())
				list.append(b)
				_body_cells[key] = list


## Value of per-vertex `values` at parameter `t` of segment `i`; NAN before the surface is solved.
static func _lerp_at(values: PackedFloat32Array, i: int, t: float) -> float:
	if i + 1 >= values.size():
		return NAN
	return lerpf(values[i], values[i + 1], t)


static func _cell(p: Vector2, size: float) -> Vector2i:
	return Vector2i(floori(p.x / size), floori(p.y / size))


## Reach indices with a segment in a cell touching `box`, ascending.
func reaches_in(box: Rect2) -> PackedInt32Array:
	var found := {}
	var c0 := _cell(box.position, CELL_M)
	var c1 := _cell(box.end, CELL_M)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var list: PackedInt32Array = _segments.get(Vector2i(cx, cy), PackedInt32Array())
			for k in range(0, list.size(), 2):
				found[list[k]] = true
	var out := PackedInt32Array(found.keys())
	out.sort()
	return out


## The reach segments indexed in the cells `box` covers, as pairs (reach, segment) in reach then
## segment order, each once: what a test of one short line against the water needs, without
## walking whole reaches (a city river has thousands of points).
func segments_in(box: Rect2) -> PackedInt32Array:
	var found := {}
	var c0 := _cell(box.position, CELL_M)
	var c1 := _cell(box.end, CELL_M)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var list: PackedInt32Array = _segments.get(Vector2i(cx, cy), PackedInt32Array())
			for k in range(0, list.size(), 2):
				found[Vector2i(list[k], list[k + 1])] = true
	var keys: Array = found.keys()
	keys.sort()
	var out := PackedInt32Array()
	for key: Vector2i in keys:
		out.append(key.x)
		out.append(key.y)
	return out


## The water of segment `i` of a reach: the quad between the vertex cross-sections (each along the
## mean normal of its segments), so neighbouring quads share an edge.
func _channel_quad(reach: Reach, i: int) -> PackedVector2Array:
	var na := WaterGeom.vertex_normal(reach.points, i)
	var nb := WaterGeom.vertex_normal(reach.points, i + 1)
	var a := reach.points[i]
	var b := reach.points[i + 1]
	var ha := reach.width[i] * 0.5
	var hb := reach.width[i + 1] * 0.5
	return PackedVector2Array([a - na * ha, b - nb * hb, b + nb * hb, a + na * ha])


static func _crossing(
	kind: StringName, index: int, a: Vector2, b: Vector2, pair: Vector2
) -> Dictionary:
	return {
		"kind": kind,
		"index": index,
		"entry": a.lerp(b, pair.x),
		"exit": a.lerp(b, pair.y),
		"t_entry": pair.x,
		"t_exit": pair.y,
	}
